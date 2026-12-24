require 'rails_helper'

# #4066 — o agente disse que já responde, e volta sozinho quando a apólice termina de ser lida. A IA é dublada; o turno, a entrega e a
# marca são os de verdade. Os dados são fictícios.
RSpec.describe Autonomia::Agents::Operate::CoberturaLidaJob, :aggregate_failures, type: :job do
  let(:account) { com_a_carteira!(conta_da_fase2).tap { |conta| conta.enable_features!(Autonomia::Agents::Tools::Native::SegurosDoCliente::FLAG) } }
  let(:agent) { ligar_o_seguro_no!(criar_principal(account)) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversa) { create(:conversation, account: account, inbox: inbox, assignee: nil) }
  let(:vinculo) do
    Autonomia::Agents::AgentInbox.create!(agent: agent, inbox: inbox, account: account, agent_bot: create(:agent_bot, account: account))
  end
  let(:apolice) { create(:carteira_apolice, account: account, bem: 'Carro Exemplo 2022 Placa: ABC1D23') }
  let(:pedida_em) { 1.minute.ago.to_i }
  let!(:pergunta) { create(:message, account: account, conversation: conversa, inbox: inbox, message_type: :incoming, content: 'Cobre vidro?') }
  let(:notas) { [] }

  around do |example|
    with_modified_env(AUTONOMIA_AGENTS_ENABLED: 'true', AI_AGENT_MEDIA: 'false', AI_HUMANIZE_DELIVERY: 'false') { example.run }
  end

  before do
    conversa.update!(ai_assignee: vinculo.agent_bot)
    guardar_pdf_na(apolice)
    apolice.update!(coberturas_do_pdf: apolice.pdf.blob_id, coberturas_pedidas_em: Time.zone.at(pedida_em))
    a_ia_responde('Cobre, sim: a franquia do para-brisa é R$ 350,00.')
  end

  def a_ia_responde(texto)
    resposta = Autonomia::Agents::AnswerResult.new(reply: texto, confidence: 0.9, handoff: { should: false, reason: nil }, used_knowledge: [],
                                                   answered_from_knowledge: false)
    allow(Autonomia::Agents::Answerer).to receive(:new) do |**opcoes|
      notas << opcoes[:query]
      instance_double(Autonomia::Agents::Answerer, answer: resposta)
    end
  end

  def lida!
    apolice.update!(coberturas: { 'linhas' => [{ 'nome' => 'Para-brisa', 'contratada' => true, 'franquia' => 'R$ 350,00' }] })
  end

  def pedido(**outros)
    { 'agente' => agent.id, 'apolice' => apolice.id, 'pedida_em' => pedida_em, 'mensagem' => pergunta.id }.merge(outros.stringify_keys)
  end

  def passo(**outros) = described_class::COMECO.merge(outros.stringify_keys)

  def rodar(contadores = {}, **outros) = described_class.new.perform(conversa.id, pedido(**outros), passo(**contadores))

  def area
    @area ||= Autonomia::Agents::Areas.vincular!(agent: criar_principal(account, nome: 'Área'), inbox: inbox)
  end

  def notas_da_equipe = conversa.messages.reload.where(private: true).pluck(:content)

  def falas = conversa.messages.reload.where(sender_type: 'AgentBot', private: false).pluck(:content)

  it 'espera a leitura terminar e volta uma vez só, falando do carro sem dizer a placa' do
    expect { rodar }.to have_enqueued_job(described_class).with(conversa.id, pedido, passo(passada: 1))
    expect(falas).to be_empty

    lida!
    2.times { rodar }
    expect(falas).to eq(['Cobre, sim: a franquia do para-brisa é R$ 350,00.'])
    expect(notas.sole).to include('foi lida', 'Carro Exemplo 2022')
    expect(notas.sole).not_to include('ABC1D23')
    expect(conversa.reload.bot_handoff_waiting?).to be(false)
  end

  it 'a leitura que não deu certo: o agente avisa, e a equipe é chamada mesmo que ele esqueça o sinal' do
    account.disable_features!('agente_so_informa')
    apolice.update!(coberturas: { 'linhas' => [] })
    rodar

    expect(notas.sole).to include('Não deu para ler')
    expect(falas.size).to eq(1)
    expect(conversa.reload.bot_handoff_waiting?).to be(true)
  end

  it 'a leitura que terminou enquanto a IA escrevia: o agente já respondeu, e a equipe não é chamada' do
    account.disable_features!('agente_so_informa')
    resposta = Autonomia::Agents::AnswerResult.new(reply: 'Cobre, sim.', confidence: 0.9, handoff: { should: false })
    allow(Autonomia::Agents::Answerer).to receive(:new) do |**opcoes|
      opcoes[:delivery].cobertura_em_maos!
      instance_double(Autonomia::Agents::Answerer, answer: resposta)
    end

    rodar({ passada: described_class::PASSADAS })
    expect(falas).to eq(['Cobre, sim.'])
    expect(conversa.reload.bot_handoff_waiting?).to be(false)
  end

  it 'a leitura que desistiu não deixa o cliente esperando o resto do prazo' do
    Carteira::Coberturas.desistiu!(apolice)

    expect { rodar }.not_to have_enqueued_job(described_class)
    expect(notas.sole).to include('Não deu para ler')
  end

  it 'a conversa que passou para outro agente que consulta os seguros, antes ou durante a escrita: ele responde' do
    lida!
    ligar_o_seguro_no!(area.agent)
    resposta = Autonomia::Agents::AnswerResult.new(reply: 'Cobre, sim.', confidence: 0.9, handoff: { should: false })
    allow(Autonomia::Agents::Answerer).to receive(:new) do
      conversa.reload.update!(ai_assignee: area.agent_bot)
      instance_double(Autonomia::Agents::Answerer, answer: resposta)
    end

    expect { rodar }.to have_enqueued_job(described_class).with(conversa.id, pedido, passo(tentativa: 1))
    expect(falas).to be_empty

    rodar({ tentativa: 1 })
    expect(conversa.messages.where(sender: area.agent_bot, private: false).pluck(:content)).to eq(['Cobre, sim.'])
    expect(notas_da_equipe).to be_empty
  end

  it 'a conversa que passou para um agente sem os seguros fica com ele, e a equipe lê numa nota o que falta responder' do
    lida!
    conversa.update!(ai_assignee: area.agent_bot)
    2.times { rodar }

    expect(falas).to be_empty
    expect(notas_da_equipe.size).to eq(1)
    expect(conversa.reload).to have_attributes(bot_handoff_waiting?: false, ai_assignee: area.agent_bot)
  end

  it 'o agente que prometeu e perdeu a ferramenta passa a conversa para a equipe' do
    lida!
    allow(Autonomia::Agents::Tools::Native::SegurosDoCliente).to receive(:ligada?).and_return(false)
    rodar
    expect(falas).to be_empty
    expect(conversa.reload.bot_handoff_waiting?).to be(true)
  end

  it 'a promessa mais nova é a que vale: a volta da leitura anterior não responde em dobro' do
    lida!
    anterior = pedido(pedida_em: pedida_em - 60)
    Autonomia::Agents::Tools::EventoDaCobertura.do_pedido(apolice).prometida!(conversa)

    described_class.new.perform(conversa.id, anterior)
    expect(falas).to be_empty
    rodar
    expect(falas.size).to eq(1)
  end

  it 'a leitura que passou do prazo também tem resposta' do
    rodar({ passada: described_class::PASSADAS })
    expect(notas.sole).to include('Não deu para ler')
  end

  it 'a apólice que saiu da carteira também tem resposta' do
    rodar(apolice: 0)
    expect(notas.sole).to include('Não deu para ler')
  end

  it 'com um atendente na conversa, ou com ela encerrada, ninguém fala por cima' do
    lida!
    conversa.resolved!
    expect { rodar }.not_to have_enqueued_job(described_class)

    conversa.update!(status: :open, assignee: create(:user, account: account, role: :agent))
    expect { rodar }.not_to have_enqueued_job(described_class)
    expect(notas).to be_empty
    expect(falas).to be_empty
    expect(notas_da_equipe.sole).to eq(I18n.t('carteira.agente.cobertura_sem_resposta', locale: account.locale))
  end

  it 'a pessoa da equipe que respondeu sem assumir a conversa também cala a volta, até enquanto a IA escreve' do
    lida!
    colega = create(:user, account: account)
    resposta = Autonomia::Agents::AnswerResult.new(reply: 'Cobre.', confidence: 0.9, handoff: { should: false })
    allow(Autonomia::Agents::Answerer).to receive(:new) do
      create(:message, account: account, conversation: conversa, inbox: inbox, message_type: :outgoing, sender: colega)
      instance_double(Autonomia::Agents::Answerer, answer: resposta)
    end

    rodar
    rodar({ tentativa: 1 })
    expect(falas).to be_empty
    expect(conversa.reload.bot_handoff_waiting?).to be(false)
  end

  it 'o turno do cliente que já respondeu com as coberturas não ganha uma segunda resposta' do
    lida!
    Autonomia::Agents::Tools::EventoDaCobertura.do_pedido(apolice).entregue!(conversa, "mensagem:#{pergunta.id}")
    create(:message, account: account, conversation: conversa, inbox: inbox, message_type: :outgoing, sender: vinculo.agent_bot,
                     content_attributes: { 'autonomia_reply_to_message_id' => pergunta.id })

    expect { rodar }.not_to have_enqueued_job(described_class)
    expect(notas).to be_empty
  end

  it 'a resposta dada no turno da passagem entre agentes também vale' do
    lida!
    Autonomia::Agents::Tools::EventoDaCobertura.do_pedido(apolice).entregue!(conversa, 'passagem:7')
    create(:message, account: account, conversation: conversa, inbox: inbox, message_type: :outgoing, sender: vinculo.agent_bot,
                     content_attributes: { 'autonomia_passagem_id' => 7 })

    rodar
    expect(notas).to be_empty
  end

  it 'durante a ligação com a agente de voz, espera' do
    lida!
    allow(Autonomia::Agents::Voz::NaLigacao).to receive(:segura?).and_return(true)

    expect { rodar }.to have_enqueued_job(described_class).with(conversa.id, pedido, passo(ligacao: 1))
    rodar({ ligacao: described_class::PASSADAS_NA_LIGACAO })
    expect(falas.size).to eq(1)
  end

  describe 'a cobertura que a agente já tinha em mãos numa ligação' do
    let(:call) do
      create(:call, account: account, inbox: inbox, conversation: conversa, contact: conversa.contact, status: 'completed',
                    meta: { Waha::Ligacoes::Ia::Ligacao::PONTE_FIM => true })
    end

    def falou_na_ligacao(texto)
      call.merge_meta!(Waha::Ligacoes::Ia::Ligacao::FALAS => [{ 'lado' => 'agente', 'texto' => texto, 'comecou' => Time.current.to_f }])
    end

    before do
      lida!
      Autonomia::Agents::Tools::EventoDaCobertura.do_pedido(apolice).entregue!(conversa, "voz:#{call.id}:#{1.minute.ago.to_f}")
    end

    it 'a despedida não vale por resposta: ela vai por escrito, e o modelo lê o que foi dito' do
      falou_na_ligacao('Até logo!')
      rodar

      expect(notas.sole).to include('foi lida', 'Até logo!')
      expect(falas).to eq(['Cobre, sim: a franquia do para-brisa é R$ 350,00.'])
    end

    it 'a pessoa já ouviu a resposta: o agente cala, sem nova tentativa, sem a equipe e sem outra volta' do
      falou_na_ligacao('Cobre, sim.')
      a_ia_responde(Autonomia::Agents::Operate::Responder::SILENCE_TOKEN)

      expect { 2.times { rodar } }.not_to have_enqueued_job(described_class)
      expect(notas.size).to eq(1)
      expect(falas).to be_empty
      expect(conversa.reload.bot_handoff_waiting?).to be(false)
    end

    it 'o áudio que caiu enquanto ela respondia: a fala vai ao modelo como a que a pessoa não ouviu' do
      falou_na_ligacao('Cobre, sim.')
      evento = Autonomia::Agents::Tools::EventoDaCobertura.do_pedido(apolice)
      ouvida = { 'lado' => 'agente', 'texto' => 'Cobre, sim.' }
      expect(evento.falas_na_ligacao(conversa)).to eq([ouvida])

      call.merge_meta!(Waha::Ligacoes::Ia::Ligacao::AUDIO_PERDIDO_ATE => 1.minute.from_now.to_f)
      expect(evento.falas_na_ligacao(conversa)).to eq([ouvida.merge('cortada' => true)])
    end

    it 'quem acabou de desligar: espera a ponte gravar o que ele não ouviu, por pouco tempo' do
      falou_na_ligacao('Cobre, sim.')
      call.merge_meta!(Waha::Ligacoes::Ia::Ligacao::PONTE_FIM => nil)

      expect { rodar }.to have_enqueued_job(described_class).with(conversa.id, pedido, passo(ponte: 1))
      expect(notas).to be_empty
      rodar({ ponte: described_class::PASSADAS_DA_PONTE })
      expect(falas.size).to eq(1)
    end

    it 'a apólice sem coberturas que a pessoa já soube na ligação: o agente não repete, e a equipe recebe a conversa' do
      account.disable_features!('agente_so_informa')
      apolice.update!(coberturas: { 'linhas' => [] })
      falou_na_ligacao('A equipe te responde isso.')
      a_ia_responde(Autonomia::Agents::Operate::Responder::SILENCE_TOKEN)

      expect { rodar }.not_to have_enqueued_job(described_class)
      expect(notas.sole).to include('Não deu para ler', 'A equipe te responde isso.')
      expect(falas).to be_empty
      expect(conversa.reload.bot_handoff_waiting?).to be(true)
    end

    it 'desligou antes de ouvir: calar continua sendo falha' do
      a_ia_responde(Autonomia::Agents::Operate::Responder::SILENCE_TOKEN)

      expect { rodar }.to have_enqueued_job(described_class).with(conversa.id, pedido, passo(tentativa: 1))
      expect(notas.sole).not_to include('durante a ligação')
    end
  end

  it 'o turno do cliente que trouxe as coberturas e não falou não vale por resposta, nem com a fala de outro turno depois' do
    lida!
    Autonomia::Agents::Tools::EventoDaCobertura.do_pedido(apolice).entregue!(conversa, "mensagem:#{pergunta.id}")
    create(:message, account: account, conversation: conversa, inbox: inbox, message_type: :outgoing, sender: vinculo.agent_bot,
                     content: 'Vence em março.', content_attributes: { 'autonomia_reply_to_message_id' => pergunta.id + 1 })

    rodar
    expect(falas).to contain_exactly('Vence em março.', 'Cobre, sim: a franquia do para-brisa é R$ 350,00.')
  end

  it 'o sinal de silêncio também é falha: o agente prometeu a resposta' do
    lida!
    a_ia_responde(Autonomia::Agents::Operate::Responder::SILENCE_TOKEN)

    expect { rodar }.to have_enqueued_job(described_class).with(conversa.id, pedido, passo(tentativa: 1))
    expect(falas).to be_empty
  end

  it 'a IA que não respondeu tenta mais uma vez e depois passa a conversa para a equipe' do
    lida!
    a_ia_responde('')
    expect { rodar }.to have_enqueued_job(described_class).with(conversa.id, pedido, passo(tentativa: 1))
    expect(conversa.reload.bot_handoff_waiting?).to be(false)

    expect { rodar({ tentativa: 1 }) }.not_to have_enqueued_job(described_class)
    expect(conversa.reload.bot_handoff_waiting?).to be(true)
  end
end
