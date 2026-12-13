require 'rails_helper'

# #3824 PR 1: a memória sob demanda lê o que este cliente já conversou com a empresa e o agente não está vendo. O leitor
# (modelo pequeno) é dublado: aqui se prova o escopo, as fontes, a queda para a palavra e o formato do que volta.
RSpec.describe Autonomia::Agents::HistoricoDoCliente do
  let(:account) { create(:account) }
  let(:inbox) { create(:channel_api, account: account, additional_attributes: { 'provider' => 'waha', 'session' => 's1' }).inbox }
  let(:contact) { create(:contact, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, contact: contact) }
  let(:agente) { create_agente }
  let(:marina) { create(:user, account: account, role: :agent, name: 'Marina') }
  let(:agora) { Time.zone.now.change(usec: 0) }
  let(:leitor) { instance_double(described_class::Leitor) }
  # O que o leitor recebeu na última chamada.
  let(:lidos) { [] }

  before do
    allow(described_class::Leitor).to receive(:new).and_return(leitor)
    acha('R$ 1.290')
  end

  def create_agente
    Autonomia::Agents::Agent.create!(account: account, name: 'Bia', agent_type: 'custom', status: :active, enabled: true,
                                     instruction: 'Atenda o cliente.', config: { 'with_knowledge' => false })
  end

  def mensagem(texto, dias_atras:, tipo: :incoming, conversa: conversation, **attrs)
    create(:message, account: account, inbox: conversa.inbox, conversation: conversa, message_type: tipo, content: texto,
                     created_at: agora - dias_atras.days, **attrs)
  end

  # A resposta do agente: sem pessoa como remetente, com a marca do agente.
  def do_agente(texto, dias_atras:, **attrs)
    create(:message, :bot_message, account: account, inbox: inbox, conversation: conversation, content: texto,
                                   created_at: agora - dias_atras.days, content_attributes: { autonomia_agent_id: agente.id }, **attrs)
  end

  # O leitor aponta as mensagens que contêm `trecho` (nenhuma, se nenhuma contém).
  def acha(*trechos)
    allow(leitor).to receive(:achar) do |_pergunta, itens|
      lidos.replace(itens)
      trechos.filter_map { |trecho| itens.index { |item| item.texto.include?(trecho) } }
    end
  end

  def buscar(pergunta = 'qual o valor do trimestral', conversa: conversation, **opcoes)
    described_class.new(conversation: conversa, agent: agente, **opcoes).buscar(pergunta)
  end

  # No fuso da conta, o mesmo da linha do tempo (#3822: a caixa com fuso vazio dava UTC, 3 horas adiante).
  def quando(mensagem)
    mensagem.created_at.in_time_zone(Crm::Timezone::Resolver.new(account: account).name_or_default).strftime('%d/%m/%Y %H:%M')
  end

  # #3822: a caixa sem fuso dava UTC, e o trecho saía 3 horas adiante do "Agora" e da linha do tempo.
  it 'o dia e a hora do trecho no fuso da conta, nunca em UTC' do
    noite = (agora - 2.days).utc.change(hour: 2, min: 0)
    preco = create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming,
                             content: 'Fechou em R$ 1.290?', created_at: noite)

    trecho = with_modified_env(CRM_DEFAULT_TIMEZONE: 'America/Sao_Paulo') { buscar.saida[:trechos].first }

    expect(preco.reload.created_at.utc.hour).to eq(2)
    expect(trecho[:quando]).to eq((noite - 3.hours).strftime('%d/%m/%Y %H:%M'))
  end

  it 'devolve o trecho que o leitor apontou, com o dia, onde, quem falou e as vizinhas, tudo lido do banco' do
    pergunta = mensagem('Quanto fica o trimestral?', dias_atras: 20)
    preco = do_agente('O trimestral sai por R$ 1.290 à vista', dias_atras: 19.99)
    depois = mensagem('Vou pensar e te falo', dias_atras: 19.98)
    visivel = mensagem('Oi de novo', dias_atras: 0.01)

    resultado = buscar(janela: [visivel.id])

    expect(resultado.saida).to eq(
      aviso: described_class::AVISO,
      trechos: [{ quando: quando(preco), onde: 'WhatsApp, esta conversa',
                  falas: [{ quem: 'Cliente', texto: 'Quanto fica o trimestral?' },
                          { quem: 'Você', texto: 'O trimestral sai por R$ 1.290 à vista' },
                          { quem: 'Cliente', texto: 'Vou pensar e te falo' }] }],
      tem_mais: false
    )
    expect(lidos.map(&:id)).to eq([pergunta.id, preco.id, depois.id])
    expect(resultado.rastro).to include(alcance: 'contato', itens: 3, lidos: 3, achados: [preco.id], caiu: nil)
    expect(described_class::AVISO).to include('diga de quando é e que vai conferir o de hoje')
  end

  it 'lê as outras conversas do contato na conta; outro contato e outra conta nunca aparecem' do
    outra_caixa = create(:channel_api, account: account).inbox
    outra = create(:conversation, account: account, inbox: outra_caixa, contact: contact)
    mensagem('Ficou marcado para sexta às 10h', dias_atras: 30, tipo: :outgoing, conversa: outra, sender: marina)
    de_outro = create(:conversation, account: account, inbox: inbox, contact: create(:contact, account: account))
    mensagem('O preço de outra pessoa é R$ 9.999', dias_atras: 5, conversa: de_outro)
    outra_conta = create(:account)
    estranha = create(:conversation, account: outra_conta, inbox: create(:channel_api, account: outra_conta).inbox)
    create(:message, account: outra_conta, inbox: estranha.inbox, conversation: estranha, content: 'R$ 7.777 de outra conta')
    acha('sexta às 10h')

    resultado = buscar('que dia ficou marcado')

    expect(lidos.map(&:texto)).to eq(['Ficou marcado para sexta às 10h'])
    expect(resultado.saida[:trechos].first).to include(onde: 'Atendimento, outra conversa',
                                                       falas: [{ quem: 'Marina, da equipe', texto: 'Ficou marcado para sexta às 10h' }])
  end

  it 'nota interna, atividade, apagada, ligação que ainda toca e o que passou de 12 meses ficam de fora; a ligação ' \
     'encerrada entra com as falas, e a que falhou vem marcada' do
    mensagem('nota da equipe', dias_atras: 3, tipo: :outgoing, private: true, sender: marina)
    mensagem('Conversa atribuída a Marina', dias_atras: 3, tipo: :activity)
    mensagem('apagada', dias_atras: 3, content_attributes: { deleted: true })
    mensagem('de 13 meses atrás', dias_atras: 400)
    do_agente('Segue o boleto', dias_atras: 2, status: :failed)
    tocando = mensagem('Ligação tocando', dias_atras: 1, tipo: :activity)
    create(:call, account: account, inbox: inbox, conversation: conversation, contact: contact, provider: :waha,
                  provider_call_id: 'C0', direction: :incoming, status: 'ringing', message: tocando)
    linha = mensagem('Ligação atendida', dias_atras: 4, tipo: :activity)
    falas = [{ 'lado' => 'cliente', 'texto' => 'pode ser na terça de manhã' }, { 'lado' => 'agente', 'texto' => 'combinado, terça às 9h' }]
    create(:call, account: account, inbox: inbox, conversation: conversation, contact: contact, provider: :waha,
                  provider_call_id: 'C1', direction: :incoming, status: 'completed', message: linha, started_at: agora - 4.days,
                  duration_seconds: 120, meta: { 'agente_ia' => agente.id, 'falas' => falas })
    acha('terça às 9h')

    resultado = buscar('o que ficou combinado na ligação')

    textos = lidos.map(&:texto)
    expect(textos.size).to eq(2)
    expect(textos.first).to include('Falas: Cliente: pode ser na terça de manhã / Atendente: combinado, terça às 9h')
    expect(textos.last).to eq('(não entregue) Segue o boleto')
    expect(lidos.first.quem).to eq('Ligação')
    expect(resultado.saida[:trechos].first[:falas].first[:quem]).to eq('Ligação')
  end

  it 'em grupo não lê nada' do
    allow(Crm::WhatsappGroupDetector).to receive(:group_conversation?).and_return(true)
    do_agente('O trimestral sai por R$ 1.290', dias_atras: 3)

    resultado = buscar

    expect(described_class.disponivel?(conversation)).to be(false)
    expect(resultado.saida).to eq(aviso: described_class::NADA, trechos: [], tem_mais: false)
    expect(resultado.rastro).to include(alcance: 'grupo')
    expect(leitor).not_to have_received(:achar)
  end

  describe 'onde a identidade do cliente não é provada' do
    let(:site) { create(:conversation, account: account, inbox: create(:inbox, account: account), contact: contact) }

    before do
      mensagem('O trimestral sai por R$ 1.290', dias_atras: 30, tipo: :outgoing)
      mensagem('Oi, tudo bem?', dias_atras: 2, conversa: site)
      acha('R$ 1.290', 'tudo bem')
    end

    it 'o chat do site sem verificação lê só a conversa atual; verificado, o contato' do
      expect(buscar(conversa: site).rastro).to include(alcance: 'conversa')
      expect(lidos.map(&:texto)).to eq(['Oi, tudo bem?'])

      site.contact_inbox.update!(hmac_verified: true)

      expect(buscar(conversa: site).rastro).to include(alcance: 'contato')
      expect(lidos.map(&:texto)).to eq(['O trimestral sai por R$ 1.290', 'Oi, tudo bem?'])
    end

    it 'o e-mail lê só a conversa atual' do
      email = create(:conversation, account: account, inbox: create(:channel_email, account: account).inbox, contact: contact)
      mensagem('Segue o pedido', dias_atras: 1, conversa: email)
      acha('pedido')

      expect(buscar(conversa: email).rastro).to include(alcance: 'conversa')
      expect(lidos.map(&:texto)).to eq(['Segue o pedido'])
    end
  end

  it 'o leitor fora do prazo cai para a busca por palavra, com o motivo no rastro' do
    mensagem('Bom dia', dias_atras: 10)
    preco = do_agente('O plano trimestral sai por R$ 1.290 à vista', dias_atras: 9)
    allow(leitor).to receive(:achar).and_raise(described_class::Leitor::Falhou, 'prazo')

    resultado = buscar('preços do plano trimestral')

    expect(resultado.rastro).to include(caiu: 'prazo', achados: [preco.id])
    expect(resultado.saida[:trechos].first[:falas].map { |fala| fala[:texto] }).to include('O plano trimestral sai por R$ 1.290 à vista')
  end

  it 'nada achado: diz para não inventar' do
    mensagem('Bom dia', dias_atras: 10)
    acha('não existe')

    expect(buscar.saida).to eq(aviso: described_class::NADA, trechos: [], tem_mais: false)
  end

  it 'a voz recebe menos: o que passa do teto fica de fora e marca tem_mais' do
    textos = (0...20).map { |n| "Mensagem #{n} #{'x' * 400}" }
    textos.each_with_index { |texto, n| mensagem(texto, dias_atras: 30 - n) }
    acha('Mensagem 0 ', 'Mensagem 7 ', 'Mensagem 14 ', 'Mensagem 19 ')

    saida = described_class.new(conversation: conversation, agent: agente).buscar('tudo', teto: described_class::TETO_VOZ).saida

    expect(saida[:trechos].size).to be_between(1, 3)
    expect(saida[:tem_mais]).to be(true)
    expect(saida.to_json.length).to be <= described_class::TETO_VOZ
  end

  it 'a mensagem achada vai inteira, mesmo com o dado no fim; as vizinhas são da mesma conversa, mesmo intercaladas' do
    outra = create(:conversation, account: account, inbox: create(:channel_api, account: account).inbox, contact: contact)
    mensagem('Quanto fica o anual?', dias_atras: 10)
    mensagem('Na outra caixa: bom dia', dias_atras: 9.9, conversa: outra)
    mensagem('Na outra caixa: tudo certo', dias_atras: 9.8, conversa: outra)
    do_agente("#{'Detalhes da cobertura. ' * 35}Total do anual: R$ 4.321", dias_atras: 9.7)
    acha('R$ 4.321')

    falas = buscar('valor do anual').saida[:trechos].first[:falas]

    expect(falas.first).to eq(quem: 'Cliente', texto: 'Quanto fica o anual?')
    expect(falas.last[:texto]).to end_with('Total do anual: R$ 4.321')
  end
end
