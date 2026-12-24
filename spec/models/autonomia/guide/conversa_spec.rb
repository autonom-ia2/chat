require 'rails_helper'

# A conversa com o Guia (#861): de quem é, o que sai junto quando ela sai e o
# histórico que o Guia lê.
RSpec.describe Autonomia::Guide::Conversa do
  let(:conta) { create(:account) }
  let(:pessoa) { create(:user, account: conta, role: :administrator) }
  let(:outra) { create(:user, account: conta) }

  def conversa_com(*idas_e_voltas, user: pessoa)
    conversa = Autonomia::Guide::Conversa.create!(account: conta, user: user, titulo: 'teste')
    idas_e_voltas.each do |pergunta, resposta|
      turno = Autonomia::Guide::Turno.abrir(conversa: conversa, pedido_id: SecureRandom.uuid, pergunta: pergunta, tela: 'home')
      turno.update!(resposta: resposta, status: resposta ? 'done' : 'failed')
    end
    conversa
  end

  it 'é só de quem perguntou' do
    minha = conversa_com(%W[oi ol\u00E1])
    conversa_com(%W[oi ol\u00E1], user: outra)

    expect(described_class.de(conta, pessoa)).to eq([minha])
  end

  it 'leva os turnos junto quando é apagada, pelo banco' do
    conversa = conversa_com(%W[oi ol\u00E1])

    described_class.where(id: conversa.id).delete_all

    expect(Autonomia::Guide::Turno.where(conversation_id: conversa.id)).to be_empty
  end

  it 'monta o histórico das idas e voltas, sem a resposta que não veio' do
    conversa = conversa_com(['quantos funis?', 'São 3.'], ['e quais?', nil], ['tenta de novo', 'Vendas, Pós e Renovação.'])

    expect(conversa.historico.map { |m| [m[:role], m[:content]] }).to eq(
      [['user', 'quantos funis?'], ['assistant', 'São 3.'], ['user', 'e quais?'], ['user', 'tenta de novo'],
       ['assistant', 'Vendas, Pós e Renovação.']]
    )
  end

  it 'fica com as últimas mensagens quando a conversa é longa' do
    conversa = conversa_com(*(1..15).map { |n| ["pergunta #{n}", "resposta #{n}"] })

    historico = conversa.historico
    expect(historico.size).to eq(Autonomia::Guide::Chat::MAX_HISTORY)
    expect(historico.last[:content]).to eq('resposta 15')
  end

  # O aviso é um turno da conversa: vinte deles depois da última pergunta apagavam tudo o que a pessoa disse.
  describe 'com avisos do Guia' do
    def avisar(conversa, quantos, assunto: 'Aviso')
      Array.new(quantos) do |n|
        aviso = Autonomia::Guide::Aviso.create!(account: conta, user: pessoa, chave: SecureRandom.uuid, gravidade: 'agir',
                                                texto: "#{assunto} #{n + 1}")
        aviso.update!(turno: Autonomia::Guide::Turno.do_aviso(conversa, aviso))
        aviso
      end
    end

    def perguntar(conversa, pergunta, resposta)
      Autonomia::Guide::Turno.abrir(conversa: conversa, pedido_id: SecureRandom.uuid, pergunta: pergunta, tela: 'home')
                             .update!(resposta: resposta, status: 'done')
    end

    def falas(conversa) = conversa.historico.pluck(:content)

    def no_historico(aviso) = "#{aviso.texto}\n(aviso #{aviso.id})"

    it 'a conversa continua inteira depois de 30 avisos, com os três últimos no fim' do
      conversa = conversa_com(*(1..10).map { |n| ["pergunta #{n}", "resposta #{n}"] })
      avisos = avisar(conversa, 30)

      expect(falas(conversa)).to eq((1..10).flat_map { |n| ["pergunta #{n}", "resposta #{n}"] } + avisos.last(3).map { |a| no_historico(a) })
    end

    it 'o aviso a que a pessoa respondeu fica no lugar dele, por mais avisos que venham depois' do
      conversa = conversa_com(['quantos funis?', 'São 3.'])
      respondido = avisar(conversa, 5, assunto: 'Queda').last
      perguntar(conversa, 'o que é isso?', 'A caixa parou.')
      novos = avisar(conversa, 30)

      expect(falas(conversa)).to eq(['quantos funis?', 'São 3.', no_historico(respondido), 'o que é isso?', 'A caixa parou.'] +
                                    novos.last(3).map { |a| no_historico(a) })
    end

    it 'o aviso que abriu a conversa fica, quando a primeira pergunta é sobre ele' do
      conversa = conversa_com
      primeiro = avisar(conversa, 1, assunto: 'Queda').first
      perguntar(conversa, 'o que é isso?', 'A caixa parou.')
      novos = avisar(conversa, 30)

      expect(falas(conversa)).to eq([no_historico(primeiro), 'o que é isso?', 'A caixa parou.'] + novos.last(3).map { |a| no_historico(a) })
    end

    it 'o aviso de uma pergunta que já saiu pelo limite sai com ela' do
      conversa = conversa_com
      antigo = avisar(conversa, 1, assunto: 'Queda').first
      perguntar(conversa, 'o que é isso?', 'A caixa parou.')
      (1..10).each { |n| perguntar(conversa, "pergunta #{n}", "resposta #{n}") }
      avisar(conversa, 3)

      expect(falas(conversa)).not_to include(no_historico(antigo), 'o que é isso?')
      expect(falas(conversa).size).to eq(Autonomia::Guide::Chat::MAX_HISTORY + 3)
    end

    it 'a mensagem do meio do trabalho vem depois do aviso de que ela fala' do
      conversa = conversa_com(['faz o relatório', 'Fiz.'])
      aviso = avisar(conversa, 1, assunto: 'Queda').first
      junta = Autonomia::Guide::Turno.abrir(conversa: conversa, pedido_id: SecureRandom.uuid, pergunta: 'o que é isso?', tela: 'home')
      Autonomia::Guide::Turno.juntar(junta.pedido_id, conversa.turnos.first.pedido_id)

      expect(falas(conversa)).to eq(['faz o relatório', no_historico(aviso), 'o que é isso?', 'Fiz.'])
    end

    it 'conversa só de avisos leva os últimos' do
      conversa = conversa_com
      avisos = avisar(conversa, 5)

      expect(falas(conversa)).to eq(avisos.last(3).map { |a| no_historico(a) })
    end
  end

  it 'usa a primeira pergunta, cortada, como título' do
    expect(described_class.titulo_para("  como   faço\n#{'x' * 200}")).to have_attributes(size: 120)
  end

  describe Autonomia::Guide::Turno do
    let(:conversa) { conversa_com }
    let(:turno) { described_class.abrir(conversa: conversa, pedido_id: SecureRandom.uuid, pergunta: 'oi', tela: 'home') }

    it 'grava o desfecho do pedido', :aggregate_failures do
      described_class.concluir(turno.pedido_id, { text: 'Pronto.', available: true, navigations: [{ route_name: 'home' }],
                                                  artigos: [], acao: { nome: 'DELETE inboxes/1' } }, { 'rodadas' => 2 })

      turno.reload
      expect(turno.status).to eq('done')
      expect(turno.resposta).to eq('Pronto.')
      expect(turno.navegacoes).to eq([{ 'route_name' => 'home' }])
      expect(turno.acao).to eq('nome' => 'DELETE inboxes/1')
      expect(turno.diagnostico).to eq('rodadas' => 2)
    end

    it 'marca retido quando o Guia não devolveu resposta' do
      described_class.concluir(turno.pedido_id, { available: true, retido: true }, {})

      expect(turno.reload.status).to eq('retido')
    end

    # O desfazer vale 5 dias; a conversa fica guardada sem prazo. Depois da
    # execução vencer, a tela ainda mostra o que o Guia fez, sem o botão.
    it 'mostra o que o Guia fez mesmo depois de a execução vencer' do
      turno.update!(passos: [{ 'frase' => 'Criei a etiqueta.', 'ok' => true }])

      expect(turno.para_tela['execucao']).to eq('passos' => [{ 'frase' => 'Criei a etiqueta.', 'ok' => true }], 'vencida' => true)
    end
  end

  # Entrega 2 — a mensagem mandada no meio do trabalho entra antes da resposta do turno que a leu.
  describe 'mensagem do meio do trabalho' do
    let(:conversa) { described_class.create!(account: conta, user: pessoa, titulo: 'teste') }

    def turno(pergunta, resposta: nil, status: 'done', junto_de: nil)
      Autonomia::Guide::Turno.abrir(conversa: conversa, pedido_id: SecureRandom.uuid, pergunta: pergunta, tela: 'home').tap do |t|
        t.update!(resposta: resposta, status: status, diagnostico: junto_de ? { 'junto_de' => junto_de } : {})
      end
    end

    it 'monta o histórico com a mensagem junta antes da resposta' do
      principal = turno('cria três etiquetas', resposta: 'Parei.')
      turno('pensei melhor, pare', status: 'junto', junto_de: principal.pedido_id)

      expect(conversa.historico.map { |m| [m[:role], m[:content]] }).to eq(
        [['user', 'cria três etiquetas'], ['user', 'pensei melhor, pare'], %w[assistant Parei.]]
      )
    end

    it 'a pergunta seguinte entra depois das mensagens que ela cobre, na ordem em que a pessoa escreveu' do
      turno('cria três etiquetas', resposta: 'Criei.')
      tardia = turno('e mais uma', status: 'junto', junto_de: 'p-seguinte')
      seguinte = turno('chama de Vendas', resposta: 'Pronto.')
      tardia.update!(diagnostico: { 'junto_de' => seguinte.pedido_id })

      expect(conversa.historico.map { |m| m[:content] })
        .to eq(['cria três etiquetas', 'Criei.', 'e mais uma', 'chama de Vendas', 'Pronto.'])
    end

    it 'a junta cujo turno ficou fora da janela entra sozinha' do
      turno('pare', status: 'junto', junto_de: 'p-antigo')

      expect(conversa.historico.map { |m| [m[:role], m[:content]] }).to eq([%w[user pare]])
    end

    it 'deixa fora o pedido que vai ser respondido agora, com as mensagens juntas a ele' do
      turno('quantos funis?', resposta: 'São 3.')
      seguinte = turno('e mais uma', status: 'pending')
      turno('chama de Vendas', status: 'junto', junto_de: seguinte.pedido_id)

      expect(conversa.historico(exceto: seguinte.pedido_id).map { |m| m[:content] }).to eq(['quantos funis?', 'São 3.'])
    end

    it 'diz à tela de quem a mensagem é junta e quando o Guia estava fora do ar', :aggregate_failures do
      principal = turno('oi', status: 'failed')
      principal.update!(diagnostico: { 'erro' => 'indisponivel' })
      junta = turno('alô?', status: 'junto', junto_de: principal.pedido_id)

      expect(principal.reload.para_tela).to include('fora_do_ar' => true, 'junto_de' => nil)
      expect(junta.para_tela).to include('junto_de' => principal.pedido_id, 'fora_do_ar' => false)
    end

    # CI do #3144: `diagnostico` não aceita nulo, e o erro era engolido — a seguinte ficava escondida como junta.
    it 'a mensagem que vira a pergunta seguinte volta a esperar resposta', :aggregate_failures do
      junta = turno('alô?', status: 'junto', junto_de: SecureRandom.uuid)

      Autonomia::Guide::Turno.reabrir(junta.pedido_id)

      expect(junta.reload).to have_attributes(status: 'pending', diagnostico: {})
      expect(junta.para_tela).to include('junto_de' => nil)
    end
  end
end
