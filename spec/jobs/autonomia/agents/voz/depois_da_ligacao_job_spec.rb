require 'rails_helper'

# #3606 C1/C4/E4 — quando a ligação com a agente de voz acaba, o agente de texto fala por escrito uma vez, se houver o
# que dizer: o combinado, o que o cliente escreveu durante a ligação e ficou sem resposta, ou a ligação que caiu. A frase
# é do modelo (dublado aqui); o sistema só conta o que aconteceu. Sem nada a dizer, nada sai.
RSpec.describe Autonomia::Agents::Voz::DepoisDaLigacaoJob, type: :job do
  let(:account) { create(:account, internal_attributes: { 'autonomia_agents_enabled' => true }) }
  let(:inbox) do
    create(:channel_api, account: account, additional_attributes: { 'provider' => 'waha', 'session' => 's1', 'c2y_calls' => true }).inbox
  end
  let(:conversation) { create(:conversation, account: account, inbox: inbox, assignee: nil) }
  let(:robo) { create(:agent_bot, account: account) }
  let(:bia) { criar_principal(account, nome: 'Bia') }
  # A última mensagem antes da ligação: a resposta do agente ao "oi" do cliente.
  let(:desde) do
    create(:message, conversation: conversation, account: account, inbox: inbox, message_type: :incoming, content: 'oi')
    create(:message, conversation: conversation, account: account, inbox: inbox, message_type: :outgoing, content: 'Oi! Como posso ajudar?').id
  end
  let(:meta) { {} }
  let(:call) do
    create(:call, account: account, inbox: inbox, conversation: conversation, provider: :waha, provider_call_id: 'C1',
                  status: 'completed', meta: { 'agente_ia' => bia.id, Waha::Ligacoes::Ia::Ligacao::DESDE => desde }.merge(meta))
  end
  let(:depois) { Autonomia::Agents::Voz::DepoisDaLigacao }
  let(:combinado) { Autonomia::Agents::Voz::Ferramentas::COMBINADO }

  around { |example| with_modified_env(AUTONOMIA_AGENTS_ENABLED: 'true') { example.run } }

  before do
    Autonomia::Agents::AgentInbox.create!(agent: bia, inbox: inbox, account: account, agent_bot: robo)
    lia_responde('Como combinamos na ligação: a visita fica para amanhã às 10h.')
  end

  def rodar(*resto) = described_class.new.perform(call.id, *resto)
  # As saídas públicas do cenário (a resposta de antes da ligação fica de fora).
  def publicas = conversation.messages.reload.where(private: false, message_type: :outgoing).where('messages.id > ?', desde)

  def nota_do_combinado = I18n.t('autonomia.voz.depois_da_ligacao.combinado', combinado: 'a corretora manda a cotação amanhã')

  # A opção do dono (LigacoesDoAgente): escrever por conta própria depois da ligação. Desligada por padrão.
  def escreve_depois(valor: true)
    bia.update!(config: bia.config.merge('calls' => { 'inbound' => true, 'escreve_depois' => valor }))
  end

  def notas = conversation.messages.reload.where(private: true)
  def estado = call.reload.meta.dig(depois::MARCA, 'estado')
  def reagendados = enqueued_jobs.select { |job| job[:job] == described_class }.map { |job| job[:args] }

  def escreveu(conteudo)
    create(:message, conversation: conversation, account: account, inbox: inbox, message_type: :incoming, content: conteudo)
  end

  describe 'com o combinado da ligação (C1) e a opção escreve_depois ligada' do
    let(:meta) { { combinado => 'visita amanhã às 10h' } }

    before { escreve_depois }

    it 'o modelo escreve o combinado, uma mensagem só, marcada com a ligação' do
      rodar

      expect(publicas.sole.content).to eq('Como combinamos na ligação: a visita fica para amanhã às 10h.')
      expect(publicas.sole.content_attributes).to include(depois::CHAVE => "ligacao:#{call.id}")
      expect(queries_da_lia.sole).to include('A ligação com a pessoa terminou agora.', '"visita amanhã às 10h"')
      expect(estado).to eq('falou')
    end

    it 'o pedido repetido (a varredura, o job duplicado) não fala de novo' do
      2.times { rodar }

      expect(publicas.count).to eq(1)
      expect(queries_da_lia.size).to eq(1)
    end

    it 'com uma pessoa da equipe dona da conversa, cala' do
      conversation.update!(assignee: create(:user, account: account, role: :agent))

      rodar

      expect(publicas).to be_empty
      expect(estado).to eq('inelegivel')
    end
  end

  # #3642 PR 0: na Lia e no contratado o resumo do pedido já foi por escrito durante a ligação; o combinado não vai de novo.
  describe 'com o combinado, a opção ligada e um contratado (#3642)' do
    let(:meta) { { combinado => 'cotação de viagem para Portugal, 2 adultos' } }

    before do
      marca = { 'modelo' => 'seguro_viagem_universal', 'nome_agente' => 'Bia', 'nome_corretora' => 'Corretora Exemplo' }
      bia.update!(config: bia.config.merge('contratado' => marca, 'calls' => { 'inbound' => true, 'escreve_depois' => true }))
    end

    it 'nada vai ao cliente: o resumo já saiu na ligação' do
      rodar

      expect(publicas).to be_empty
      expect(queries_da_lia).to be_empty
      expect(estado).to eq('nada_a_dizer')
    end
  end

  describe 'com o combinado e a opção escreve_depois desligada (o padrão)' do
    let(:meta) { { combinado => 'visita amanhã às 10h' } }

    it 'nada vai ao cliente: o combinado fica só no resumo e na nota' do
      rodar

      expect(publicas).to be_empty
      expect(queries_da_lia).to be_empty
      expect(estado).to eq('nada_a_dizer')
    end

    it 'com mensagem segurada, o turno responde a ela, sem mandar o combinado' do
      call
      escreveu('e o valor?')

      rodar

      expect(publicas.count).to eq(1)
      expect(queries_da_lia.sole).to include('Durante a ligação a pessoa escreveu aqui')
      expect(queries_da_lia.sole).not_to include('visita amanhã às 10h')
    end
  end

  it 'sem combinado, sem mensagem segurada e sem queda: nada sai e o modelo não é chamado' do
    call

    rodar

    expect(publicas).to be_empty
    expect(queries_da_lia).to be_empty
    expect(estado).to eq('nada_a_dizer')
  end

  it 'o cliente escreveu durante a ligação (C4): o turno responde, já com a mensagem dele, e responde a última' do
    call
    ultima = escreveu('mandei a foto do documento')

    rodar

    expect(publicas.sole.content_attributes).to include('autonomia_reply_to_message_id' => ultima.id)
    expect(queries_da_lia.sole).to include('Durante a ligação a pessoa escreveu aqui')
  end

  it 'a mensagem que já teve resposta depois dela não conta como segurada' do
    call
    escreveu('obrigado')
    create(:message, conversation: conversation, account: account, inbox: inbox, message_type: :outgoing, content: 'De nada!')

    rodar

    expect(estado).to eq('nada_a_dizer')
  end

  describe 'o cliente escreveu e ligou logo em seguida' do
    # O turno da mensagem (o debounce) caiu já com a ligação em curso e foi segurado: ela é anterior ao DESDE.
    let(:desde) { escreveu('te mandei a foto, vou ligar').id }

    it 'a mensagem segurada é respondida depois da ligação' do
      rodar

      expect(publicas.sole.content_attributes).to include('autonomia_reply_to_message_id' => desde)
    end
  end

  it 'o que a agente mandou por escrito na ligação não conta como resposta ao que o cliente escreveu' do
    call
    pergunta = escreveu('e o horário de sábado?')
    create(:message, conversation: conversation, account: account, inbox: inbox, message_type: :outgoing, sender: robo, content: 'Rua A, 10',
                     content_attributes: { Autonomia::Agents::Voz::Ferramentas::MARCA_DO_ENVIO => call.id })

    rodar

    expect(publicas.where.not(content: 'Rua A, 10').sole.content_attributes).to include('autonomia_reply_to_message_id' => pergunta.id)
  end

  it 'o material que uma ferramenta mandou na ligação não conta como resposta à pergunta escrita' do
    call
    pergunta = escreveu('quanto custa o plano X?')
    create(:message, conversation: conversation, account: account, inbox: inbox, message_type: :outgoing, sender: robo,
                     content: 'folheto.pdf')

    rodar

    expect(publicas.where.not(content: 'folheto.pdf').sole.content_attributes).to include('autonomia_reply_to_message_id' => pergunta.id)
  end

  it 'a resposta da passagem que saiu durante a ligação conta como resposta: nada a dizer depois' do
    call
    escreveu('pode me passar para o financeiro?')
    create(:message, conversation: conversation, account: account, inbox: inbox, message_type: :outgoing, sender: robo,
                     content: 'Já passei para o financeiro.',
                     content_attributes: { Autonomia::Agents::Operate::ResponderAPassagem::CHAVE => 1 })

    rodar

    expect(estado).to eq('nada_a_dizer')
  end

  # #3967: sem isto, o PDF sem legenda que o leitor não abriu some no turno de depois.
  it 'o PDF que o leitor não abriu, mandado durante a ligação, chega ao agente como aviso' do
    call
    escreveu('segue')
    aviso = { name: 'edital.pdf', text: 'não abriu', checksum: 'c' }
    com_aviso = Autonomia::Agents::Operate::MessageMedia::Result.new(images: [], transcripts: [], documents: [aviso])
    allow(Autonomia::Agents::Contratados::PdfSemLeitura).to receive(:completar).and_return(com_aviso)

    with_modified_env(AI_AGENT_MEDIA: 'true') { rodar }

    expect(Autonomia::Agents::Answerer).to have_received(:new).with(hash_including(documents: [aviso]))
  end

  it 'a busca na base procura o que o cliente escreveu na ligação, não o aviso do sistema' do
    call
    escreveu('qual o endereço da unidade Centro?')
    allow(Autonomia::Agents::RetrievalQuery).to receive(:new).and_return(instance_double(Autonomia::Agents::RetrievalQuery, call: nil))

    rodar

    expect(Autonomia::Agents::RetrievalQuery).to have_received(:new).with(hash_including(query: 'qual o endereço da unidade Centro?'))
  end

  it 'o agente não pode mais responder e o cliente ficou sem resposta: a equipe recebe a nota' do
    call
    escreveu('qual o endereço?')
    conversation.update!(assignee: create(:user, account: account, role: :agent))
    allow(Autonomia::Agents::Voz::AvisoAEquipe).to receive(:avisar_e_anotar).and_return([true, true])

    rodar

    expect(publicas).to be_empty
    expect(Autonomia::Agents::Voz::AvisoAEquipe).to have_received(:avisar_e_anotar)
      .with(hash_including(nota: I18n.with_locale(account.locale) { I18n.t('autonomia.voz.depois_da_ligacao.sem_resposta', agente: bia.name) }))
    expect(estado).to eq('inelegivel')
  end

  # #4147: o que a ligação deixou por mandar é de quem ligou, e a resposta iria para o número novo.
  it 'a ficha mudou de número depois da ligação, e o agente tinha mostrado o seguro: não escreve, e a equipe recebe a nota' do
    call
    escreveu('qual o endereço?')
    Carteira::Confirmacao.mostrou!(conversation.contact_inbox, account)
    travel 1.minute
    conversation.contact.update!(additional_attributes: { Carteira::NumeroDaConversa::TROCOU_EM => Time.current.to_f })
    allow(Autonomia::Agents::Voz::AvisoAEquipe).to receive(:avisar_e_anotar).and_return([true, true])

    rodar

    expect(publicas).to be_empty
    expect(Autonomia::Agents::Voz::AvisoAEquipe).to have_received(:avisar_e_anotar)
    expect(estado).to eq('mudou_de_numero')
  end

  it 'a mensagem que chegou depois do fim da ligação é do turno normal do cliente, não deste' do
    call.update!(meta: call.reload.meta.merge(depois::ATE => conversation.messages.maximum(:id)))
    escreveu('outra coisa')

    rodar

    expect(estado).to eq('nada_a_dizer')
  end

  it 'as pendentes respondidas pelo turno normal enquanto este pensava: não posta por cima' do
    call
    pergunta = escreveu('qual o valor?')
    evento = depois.new(call)
    evento.pendentes
    create(:message, conversation: conversation, account: account, inbox: inbox, message_type: :outgoing, sender: robo, content: 'segue o PDF')
    expect(evento.respondidas?).to be(false)

    create(:message, conversation: conversation, account: account, inbox: inbox, message_type: :outgoing, sender: robo, content: 'R$ 100',
                     content_attributes: { 'autonomia_reply_to_message_id' => pergunta.id })
    expect(evento.respondidas?).to be(true)
  end

  describe 'o que a agente disse que mandou e não saiu (#3759)' do
    def resumo_com_falta = call.merge_meta!('resumo' => { 'estado' => 'pronto', 'falta_enviar' => 'o comparativo da cotação' })

    it 'mesmo sem a opção escreve_depois, o turno de depois fala, com o que falta' do
      resumo_com_falta

      expect(depois.new(call).tem_o_que_dizer?).to be(true)
      expect(depois.new(call).nota_do_sistema).to include('"o comparativo da cotação"')
    end

    it 'o turno fala e a equipe é avisada do que não saiu' do
      resumo_com_falta

      rodar

      expect(estado).to eq('falou')
      expect(notas.pluck(:content).join).to include('"o comparativo da cotação"')
    end

    it 'o turno que já tinha terminado sem nada a dizer é pedido de novo quando o resumo fica pronto' do
      depois.new(call).marcar!('nada_a_dizer')
      resumo_com_falta

      depois.resumo_pronto!(call)
      expect(reagendados).to eq([[call.id]])
      expect(estado).to eq(depois::PEDIDO)
    end

    # O turno que respondeu o que o cliente escreveu na ligação antes de o resumo ficar pronto: a fala publicada vira
    # 'ja_falou' (nada sai de novo) e a equipe fica sabendo do que faltou. Com a equipe já chamada, nada.
    it 'o turno que já falou não fala de novo, mas a equipe fica sabendo do que o resumo achou depois' do
      depois.new(call).marcar!('falou')
      create(:message, conversation: conversation, account: account, inbox: inbox, message_type: :outgoing, content: 'Oi!',
                       content_attributes: { depois::CHAVE => depois.new(call).marca })
      resumo_com_falta

      depois.resumo_pronto!(call)
      expect(reagendados).to eq([[call.id]])

      perform_enqueued_jobs
      expect(estado).to eq('ja_falou')
      expect(notas.pluck(:content).join).to include('"o comparativo da cotação"')

      clear_enqueued_jobs
      depois.resumo_pronto!(call)
      expect(reagendados).to be_empty
    end

    it 'a ligação que caiu sem crédito não é pedida de novo (o turno não fala nela)' do
      call.merge_meta!(Waha::Ligacoes::Ia::FimRuim::MARCA => 'sem_credito')
      depois.new(call).marcar!('nada_a_dizer')
      resumo_com_falta

      depois.resumo_pronto!(call)
      expect(reagendados).to be_empty
    end
  end

  # #3759, a ligação 9: a agente disse "vou cotar aqui, fica comigo" e não cotou; o turno de depois saía "nada_a_dizer".
  describe 'o que a agente ficou de fazer na ligação e não fez (#3759)' do
    def resumo_com_pendencia = call.merge_meta!('resumo' => { 'estado' => 'pronto', 'ficou_por_fazer' => 'cotar a outra viagem' })

    it 'mesmo sem a opção escreve_depois, o turno de depois fala, com o que ficou por fazer' do
      resumo_com_pendencia

      expect(depois.new(call).tem_o_que_dizer?).to be(true)
      expect(depois.new(call).nota_do_sistema).to include("#{Autonomia::Agents::Voz::TardioDaLigacao::FICOU_POR_FAZER} \"cotar a outra viagem\"")
    end

    it 'o turno fala e a equipe é avisada do que ficou por fazer' do
      resumo_com_pendencia

      rodar

      expect(estado).to eq('falou')
      expect(notas.pluck(:content).join).to include('"cotar a outra viagem"')
    end

    # Codex, #3759: o resumo fica pronto enquanto o turno responde ao que o cliente escreveu na ligação.
    it 'o resumo que chega com o turno falando não se perde: a equipe fica sabendo' do
      call
      escreveu('me manda por aqui também?')
      resultado = Struct.new(:status, :message, :error).new(:replied, nil, nil)
      responder = instance_double(Autonomia::Agents::Operate::ResponderDepoisDaLigacao)
      allow(Autonomia::Agents::Operate::ResponderDepoisDaLigacao).to receive(:new).and_return(responder)
      allow(responder).to receive(:perform) do
        resposta = create(:message, conversation: conversation, account: account, inbox: inbox, message_type: :outgoing, content: 'Mando sim!',
                                    content_attributes: { depois::CHAVE => depois.new(call).marca })
        resumo_com_pendencia
        resultado.message = resposta
        resultado
      end

      rodar
      expect(reagendados).to eq([[call.id]])
      expect(estado).to eq(depois::PEDIDO)

      perform_enqueued_jobs
      expect(estado).to eq('ja_falou')
      expect(notas.pluck(:content).join).to include('"cotar a outra viagem"')
    end

    # O pedido que a voz não fez (NAO_FEITA) é o mesmo que o resumo descreve: uma ordem só ao modelo, uma nota só à equipe.
    it 'com o pedido não feito na ligação, vai só o que ficou por fazer, que tem os dados' do
      call.merge_meta!(Waha::Ligacoes::Ia::EsperaDaFerramenta::TARDIOS => [Waha::Ligacoes::Ia::EsperaDoApoio::NAO_FEITA])
      resumo_com_pendencia

      nota = depois.new(call).nota_do_sistema
      expect(nota).to include(Autonomia::Agents::Voz::TardioDaLigacao::FICOU_POR_FAZER)
      expect(nota).not_to include(Autonomia::Agents::Voz::TardioDaLigacao::PEDIDO_NAO_FEITO)
    end

    it 'o turno que já tinha terminado sem nada a dizer é pedido de novo quando o resumo fica pronto' do
      depois.new(call).marcar!('nada_a_dizer')
      resumo_com_pendencia

      depois.resumo_pronto!(call)

      expect(reagendados).to eq([[call.id]])
    end
  end

  it 'o cartão da ligação da API oficial ("WhatsApp Call") não é pendente do cliente (#3759)' do
    call
    create(:message, conversation: conversation, account: account, inbox: inbox, message_type: :incoming,
                     content: 'WhatsApp Call', content_type: :voice_call)

    expect(depois.new(call).pendentes).to be_empty
  end

  describe 'a ligação caiu' do
    let(:meta) { { Waha::Ligacoes::Ia::FimRuim::MARCA => 'ia_caiu' } }

    it 'com a opção escreve_depois, o modelo chama o cliente para seguir por aqui' do
      escreve_depois
      rodar

      expect(publicas.count).to eq(1)
      expect(queries_da_lia.sole).to include('A ligação com a pessoa caiu agora')
    end

    it 'com a opção desligada, nada vai ao cliente' do
      rodar

      expect(publicas).to be_empty
      expect(estado).to eq('nada_a_dizer')
    end
  end

  describe 'acabou o crédito' do
    let(:meta) { { Waha::Ligacoes::Ia::FimRuim::MARCA => 'sem_credito', combinado => 'visita amanhã' } }

    it 'não escreve: a mesma chave não tem crédito, e a equipe já recebeu a conversa' do
      rodar

      expect(publicas).to be_empty
      expect(queries_da_lia).to be_empty
    end
  end

  describe 'a IA falha' do
    before { lia_responde(nil) }

    it 'uma nova tentativa, com espera; falhou de novo com o cliente sem resposta, a equipe é chamada com nota' do
      call
      escreveu('e o valor?')
      allow(Autonomia::Agents::Voz::AvisoAEquipe).to receive(:avisar_quem_cuida).and_return(true)

      rodar
      expect(reagendados).to eq([[call.id, 0, 1]])
      expect(estado).to eq(depois::PEDIDO)

      rodar(0, 1)
      expect(publicas).to be_empty
      expect(estado).to eq('falhou')
      expect(notas.sole.content).to eq(I18n.t('autonomia.voz.depois_da_ligacao.sem_resposta', agente: 'Bia'))
    end
  end

  describe 'o combinado depende da equipe (E4)' do
    let(:meta) { { combinado => 'a corretora manda a cotação amanhã', Autonomia::Agents::Voz::Ferramentas::DA_EQUIPE => true } }

    before { escreve_depois }

    it 'depois da fala, a Atribuição recebe a conversa com a nota "Combinado na ligação: …" e o aviso da agente' do
      account.enable_features!(Autonomia::Agents::AgenteSoInforma::FLAG)
      allow(Autonomia::Agents::AgenteSoInforma).to receive(:fala_comecou!)
      allow(Autonomia::Agents::AgenteSoInforma).to receive(:fala_terminou!).and_return('agendada')

      rodar

      expect(publicas.count).to eq(1)
      expect(notas.sole.content).to eq(nota_do_combinado)
      expect(Autonomia::Agents::AgenteSoInforma).to have_received(:fala_comecou!)
        .with(agent: bia, conversation: conversation, reason: 'human_requested', message: nil)
      expect(Autonomia::Agents::AgenteSoInforma).to have_received(:fala_terminou!).with(conversation)
    end

    it 'o job que morreu depois de falar: a varredura retoma, não fala de novo e chama a equipe uma vez só' do
      allow(Autonomia::Agents::Voz::AvisoAEquipe).to receive(:avisar_quem_cuida).and_return(true)
      create(:message, conversation: conversation, account: account, inbox: inbox, message_type: :outgoing, content: 'Combinado!',
                       content_attributes: { depois::CHAVE => "ligacao:#{call.id}" })

      rodar
      call.update!(meta: call.reload.meta.merge(depois::MARCA => { 'estado' => depois::PEDIDO }))
      rodar

      expect(queries_da_lia).to be_empty
      expect(estado).to eq('ja_falou')
      expect(notas.sole.content).to eq(nota_do_combinado)
    end

    it 'a nota que já entrou não sai de novo (o job morreu antes de marcar a equipe)' do
      call
      allow(Autonomia::Agents::Voz::AvisoAEquipe).to receive(:avisar_e_anotar).and_call_original
      create(:message, conversation: conversation, account: account, inbox: inbox, message_type: :outgoing, private: true,
                       content: nota_do_combinado)
      create(:message, conversation: conversation, account: account, inbox: inbox, message_type: :outgoing, content: 'Combinado!',
                       content_attributes: { depois::CHAVE => "ligacao:#{call.id}" })

      rodar

      expect(Autonomia::Agents::Voz::AvisoAEquipe).not_to have_received(:avisar_e_anotar)
      expect(notas.count).to eq(1)
      expect(estado).to eq('ja_falou')
    end

    it 'a conversa tinha dona no toque: fica com ela, que recebe só a nota da dona (sem a do combinado)' do
      marina = create(:user, account: account, role: :agent, name: 'Marina')
      create(:inbox_member, user: marina, inbox: inbox)
      conversation.update!(assignee: marina)
      call.update!(meta: call.meta.merge(Waha::Ligacoes::NotaParaADona::DONA => marina.id))
      allow(Autonomia::Agents::Voz::AvisoAEquipe).to receive(:avisar_e_anotar)

      rodar

      expect(Autonomia::Agents::Voz::AvisoAEquipe).not_to have_received(:avisar_e_anotar)
      expect(notas).to be_empty
      expect(conversation.reload.assignee).to eq(marina)
    end

    it 'a nota que não entrou deixa o pedido em aberto, para a varredura tentar de novo' do
      allow(Autonomia::Agents::Voz::AvisoAEquipe).to receive(:avisar_e_anotar).and_return([true, false])
      call.update!(meta: call.reload.meta.merge(depois::MARCA => { 'estado' => depois::PEDIDO }))

      rodar

      expect(publicas.count).to eq(1)
      expect(estado).to eq(depois::PEDIDO)
    end

    it 'com a opção desligada, o combinado não vai ao cliente, mas a equipe recebe a nota' do
      escreve_depois(valor: false)
      allow(Autonomia::Agents::Voz::AvisoAEquipe).to receive(:avisar_quem_cuida).and_return(true)

      rodar

      expect(publicas).to be_empty
      expect(notas.sole.content).to eq(nota_do_combinado)
      expect(estado).to eq('nada_a_dizer')
    end

    it 'sem a flag agente_so_informa, a conversa passa para a equipe e fica esperando uma pessoa' do
      account.disable_features!(Autonomia::Agents::AgenteSoInforma::FLAG)
      conversation.update!(status: :pending)

      rodar

      expect(publicas.count).to eq(1)
      expect(conversation.reload).to be_bot_handoff_waiting
      expect(notas.pluck(:content)).to include(nota_do_combinado)
    end
  end

  # #3642 A1 — a ferramenta que a agente chamou na ligação e respondeu depois que ela deixou de esperar (ou não respondeu
  # até o fim). O cliente ouviu que o resultado chegaria por escrito: chega, sem chamar a ferramenta de novo.
  describe 'resultado de ferramenta que chegou tarde' do
    let(:tardios) { Waha::Ligacoes::Ia::EsperaDaFerramenta::TARDIOS }

    def nota_da_ferramenta(nome, chave = 'ferramenta_pedido_incerto')
      I18n.with_locale(account.locale) { I18n.t("autonomia.voz.depois_da_ligacao.#{chave}", agente: bia.name, ferramentas: nome) }
    end

    describe 'que saiu depois do teto' do
      let(:meta) { { tardios => [{ 'ferramenta' => 'consultar_pedido', 'estado' => 'saiu', 'saida' => '{"status":"enviado"}' }] } }

      it 'vai por escrito, com o resultado como dado do sistema, sem chamar a equipe' do
        allow(Autonomia::Agents::Voz::AvisoAEquipe).to receive(:avisar_e_anotar)

        rodar

        expect(publicas.count).to eq(1)
        expect(queries_da_lia.sole).to include('consultar_pedido', '{\\"status\\":\\"enviado\\"}', 'Não chame a ferramenta de novo')
        expect(Autonomia::Agents::Voz::AvisoAEquipe).not_to have_received(:avisar_e_anotar)
        expect(estado).to eq('falou')
      end

      it 'o turno não pode falar (uma pessoa assumiu): a equipe é chamada para responder, o resultado não some' do
        conversation.update!(assignee: create(:user, account: account, role: :agent))
        allow(Autonomia::Agents::Voz::AvisoAEquipe).to receive(:avisar_e_anotar).and_return([true, true])

        rodar

        expect(publicas).to be_empty
        expect(Autonomia::Agents::Voz::AvisoAEquipe).to have_received(:avisar_e_anotar)
          .with(hash_including(nota: nota_da_ferramenta('Consultar pedido', 'ferramenta_sem_retorno')))
        expect(estado).to eq('inelegivel')
      end
    end

    describe 'que saiu cifrado e não abre mais' do
      let(:meta) { { tardios => [{ 'ferramenta' => 'ler_edital_garantia', 'estado' => 'saiu', 'saida' => 'x' }] } }

      it 'vale como falha para o modelo e para a equipe, que é chamada para responder', :aggregate_failures do
        allow(Autonomia::Agents::Voz::AvisoAEquipe).to receive(:avisar_e_anotar).and_return([true, true])

        rodar

        expect(queries_da_lia.sole).to include('ler_edital_garantia', 'não deu certo')
        expect(Autonomia::Agents::Voz::AvisoAEquipe).to have_received(:avisar_e_anotar)
          .with(hash_including(nota: nota_da_ferramenta('Ler o edital ou o contrato', 'ferramenta_sem_retorno')))
      end
    end

    describe 'que falhou depois do teto' do
      let(:meta) { { tardios => [{ 'ferramenta' => 'consultar_pedido', 'estado' => 'falhou' }] } }

      it 'o modelo diz que alguém da equipe vê, sem detalhe técnico, e a equipe é chamada para responder' do
        allow(Autonomia::Agents::Voz::AvisoAEquipe).to receive(:avisar_e_anotar).and_return([true, true])

        rodar

        expect(queries_da_lia.sole).to include('consultar_pedido', 'não deu certo', 'Não chame de novo')
        expect(Autonomia::Agents::Voz::AvisoAEquipe).to have_received(:avisar_e_anotar)
          .with(hash_including(nota: nota_da_ferramenta('Consultar pedido', 'ferramenta_sem_retorno')))
      end
    end

    # #3759: o backend do GPT-Live falhou ou não respondeu, e a voz prometeu mandar por escrito.
    describe 'que a voz não conseguiu fazer e prometeu por escrito' do
      let(:meta) { { tardios => [Waha::Ligacoes::Ia::EsperaDoApoio::NAO_FEITA] } }

      it 'o turno de depois faz por escrito, sem chamar a equipe' do
        allow(Autonomia::Agents::Voz::AvisoAEquipe).to receive(:avisar_e_anotar)

        rodar

        expect(publicas.count).to eq(1)
        expect(queries_da_lia.sole).to include('não repita', 'veja agora com as suas ferramentas', 'Se era fechar, emitir', 'sinal de silêncio')
        expect(Autonomia::Agents::Voz::AvisoAEquipe).not_to have_received(:avisar_e_anotar)
      end

      it 'o turno não pode falar (uma pessoa assumiu): a equipe é chamada, o pedido não some' do
        conversation.update!(assignee: create(:user, account: account, role: :agent))
        allow(Autonomia::Agents::Voz::AvisoAEquipe).to receive(:avisar_e_anotar).and_return([true, true])

        rodar

        expect(publicas).to be_empty
        expect(Autonomia::Agents::Voz::AvisoAEquipe).to have_received(:avisar_e_anotar)
          .with(hash_including(nota: I18n.with_locale(account.locale) do
            I18n.t('autonomia.voz.depois_da_ligacao.pedido_sem_retorno', agente: bia.name)
          end))
      end
    end

    describe 'que escreve e não confirmou até o fim' do
      let(:meta) { { tardios => [{ 'ferramenta' => 'emitir_apolice', 'estado' => 'incerta' }] } }

      before { allow(Autonomia::Agents::Voz::AvisoAEquipe).to receive(:avisar_e_anotar).and_return([true, true]) }

      it 'o modelo diz que a equipe confere, sem repetir, e a equipe é chamada para conferir' do
        rodar

        expect(publicas.count).to eq(1)
        expect(queries_da_lia.sole).to include('emitir_apolice', 'Não chame de novo')
        expect(Autonomia::Agents::Voz::AvisoAEquipe).to have_received(:avisar_e_anotar)
          .with(hash_including(nota: nota_da_ferramenta('Emitir apolice')))
      end

      it 'com o combinado que depende da equipe, as duas coisas vão na mesma nota' do
        call.merge_meta!(combinado => 'a corretora manda a cotação amanhã', Autonomia::Agents::Voz::Ferramentas::DA_EQUIPE => true)

        rodar

        nota = "#{nota_do_combinado}\n#{nota_da_ferramenta('Emitir apolice')}"
        expect(Autonomia::Agents::Voz::AvisoAEquipe).to have_received(:avisar_e_anotar).once.with(hash_including(nota: nota))
      end

      it 'a conversa tinha dona no toque: a nota a menciona e a conversa fica com ela, sem a Atribuição' do
        marina = create(:user, account: account, role: :agent, name: 'Marina')
        create(:inbox_member, user: marina, inbox: inbox)
        conversation.update!(assignee: marina)
        call.update!(meta: call.meta.merge(Waha::Ligacoes::NotaParaADona::DONA => marina.id))

        rodar

        expect(Autonomia::Agents::Voz::AvisoAEquipe).not_to have_received(:avisar_e_anotar)
        expect(notas.sole.content).to include(nota_da_ferramenta('Emitir apolice'), 'mention://user/')
        expect(conversation.reload.assignee).to eq(marina)
      end
    end

    # #3759: a nota é para a equipe, com o nome que ela reconhece, não o nome técnico que o modelo chama.
    describe 'o nome da ferramenta na nota' do
      let(:meta) do
        { tardios => [{ 'ferramenta' => 'agenda_da_clinica', 'estado' => 'incerta' },
                      { 'ferramenta' => 'cotar_seguro_viagem', 'estado' => 'incerta' },
                      { 'ferramenta' => 'mandar_por_escrito', 'estado' => 'incerta' },
                      { 'ferramenta' => 'ferramenta_apagada', 'estado' => 'incerta' }] }
      end

      before do
        Autonomia::Agents::Tool.create!(account: account, agent: bia, name: 'Agenda da clínica', slug: 'agenda_da_clinica',
                                        endpoint_url: 'https://adapters.example.com/agenda', param_schema: [])
        allow(Autonomia::Agents::Voz::AvisoAEquipe).to receive(:avisar_e_anotar).and_return([true, true])
      end

      it 'usa o nome da tela, o da ferramenta pronta, o da voz e, sem nenhum, o técnico legível' do
        rodar

        da_voz = I18n.t('autonomia.voz.depois_da_ligacao.ferramentas.mandar_por_escrito', locale: account.locale)
        nomes = "Agenda da clínica, Cotar seguro viagem, #{da_voz}, Ferramenta apagada"
        expect(Autonomia::Agents::Voz::AvisoAEquipe).to have_received(:avisar_e_anotar)
          .with(hash_including(nota: nota_da_ferramenta(nomes)))
      end
    end

    describe 'sem crédito e com a ferramenta sem confirmação' do
      let(:meta) do
        { Waha::Ligacoes::Ia::FimRuim::MARCA => 'sem_credito', tardios => [{ 'ferramenta' => 'emitir_apolice', 'estado' => 'incerta' }] }
      end

      it 'o resultado que chegou e não foi mandado também vai para a equipe responder' do
        call.merge_meta!(tardios => [{ 'ferramenta' => 'emitir_apolice', 'estado' => 'incerta' },
                                     { 'ferramenta' => 'consultar_pedido', 'estado' => 'saiu', 'saida' => '{}' }])
        allow(Autonomia::Agents::Voz::AvisoAEquipe).to receive(:avisar_e_anotar).and_return([true, true])

        rodar

        nota = "#{nota_da_ferramenta('Emitir apolice')}\n#{nota_da_ferramenta('Consultar pedido', 'ferramenta_sem_retorno')}"
        expect(Autonomia::Agents::Voz::AvisoAEquipe).to have_received(:avisar_e_anotar).with(hash_including(nota: nota))
      end

      it 'não escreve, mas a equipe é chamada para conferir' do
        allow(Autonomia::Agents::Voz::AvisoAEquipe).to receive(:avisar_e_anotar).and_return([true, true])

        rodar

        expect(publicas).to be_empty
        expect(Autonomia::Agents::Voz::AvisoAEquipe).to have_received(:avisar_e_anotar)
          .with(hash_including(nota: nota_da_ferramenta('Emitir apolice')))
      end
    end
  end
end
