require 'rails_helper'

# #3606 (decisão do Rodrigo em 10/12): a nota interna da equipe chega ao agente só neutralizada. O modelo é dublado.
RSpec.describe Autonomia::Agents::NotaParaOAgente do
  let(:account) { conta_da_fase2 }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
  let(:marina) { create(:user, account: account, role: :agent, name: 'Marina') }
  let(:nota) do
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :outgoing, private: true,
                     sender: marina, content: 'não dê desconto pra esse cara que tem jeito de burro')
  end
  let(:cliente) { instance_double(Crm::Ai::ResponsesClient) }

  around do |example|
    with_modified_env(AUTONOMIA_AGENTS_ENABLED: 'true', CRM_AI_ENABLED: 'true') { example.run }
  end

  before do
    allow(Crm::Ai::CredentialResolver).to receive(:new).and_return(instance_double(Crm::Ai::CredentialResolver, resolve: 'chave'))
    allow(Crm::Ai::ResponsesClient).to receive(:new).and_return(cliente)
  end

  def responde(tipo, fato = '')
    allow(cliente).to receive(:create).and_return(text: { tipo: tipo, fato: fato }.to_json)
  end

  it 'grava só o fato neutro, com o hash do conteúdo e o modelo, pela chave da conta e no modelo barato' do
    responde('fato', 'Não oferecer desconto a este cliente.')

    described_class.new(nota).perform

    guardada = nota.reload.content_attributes[described_class::CHAVE]
    expect(guardada).to eq('fato' => 'Não oferecer desconto a este cliente.', 'origem' => described_class.origem(nota),
                           'modelo' => 'gpt-6-luna')
    expect(described_class.fato(nota)).to eq('Não oferecer desconto a este cliente.')
    expect(nota.content).to eq('não dê desconto pra esse cara que tem jeito de burro')
    expect(Crm::Ai::ResponsesClient).to have_received(:new).with(hash_including(feature: 'agente_nota', account: account))
    expect(cliente).to have_received(:create).with(hash_including(model: 'gpt-6-luna', input: nota.content,
                                                                  schema: described_class::SCHEMA))
  end

  it '"nada a usar": a versão fica em dia, sem fato' do
    responde('nada_a_usar')

    described_class.new(nota).perform

    expect(described_class.em_dia?(nota.reload)).to be(true)
    expect(described_class.fato(nota)).to be_nil
  end

  it 'gravar a versão neutra não dispara evento de mensagem atualizada (não enfileira a si mesma)' do
    responde('fato', 'Não oferecer desconto a este cliente.')
    nota
    allow(Rails.configuration.dispatcher).to receive(:dispatch)

    described_class.new(nota).perform

    expect(Rails.configuration.dispatcher).not_to have_received(:dispatch).with(Message::MESSAGE_UPDATED, any_args)
  end

  it 'resposta fora do schema e conta sem chave de IA viram erro, sem gravar nada' do
    responde('talvez')
    expect { described_class.new(nota).perform }.to raise_error(described_class::InvalidAnswer)

    allow(Crm::Ai::CredentialResolver).to receive(:new).and_return(instance_double(Crm::Ai::CredentialResolver, resolve: nil))
    expect { described_class.new(nota).perform }.to raise_error(described_class::Unavailable)
    expect(nota.reload.content_attributes).not_to have_key(described_class::CHAVE)
  end

  describe '.serve? e .enfileirar' do
    it 'só a nota privada de pessoa, com texto, numa conta com a Fase 2 e os Agentes' do
      publica = create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :outgoing,
                                 sender: marina, content: 'Oi')
      do_robo = create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :outgoing,
                                 private: true, sender: create(:agent_bot, account: account), content: 'aviso')

      expect([nota, publica, do_robo].map { |mensagem| described_class.serve?(mensagem) }).to eq([true, false, false])
    end

    it 'conta sem a Fase 2: não enfileira nem chama o modelo' do
      account.update!(internal_attributes: account.internal_attributes.merge('autonomia_agents_fase2' => false))

      expect { described_class.enfileirar(nota.reload) }.not_to have_enqueued_job(Autonomia::Agents::NotaParaOAgenteJob)
      expect(Crm::Ai::ResponsesClient).not_to have_received(:new)
    end

    it 'nota sem versão em dia: enfileira uma vez por janela; em dia, não enfileira' do
      expect { 2.times { described_class.enfileirar(nota) } }
        .to have_enqueued_job(Autonomia::Agents::NotaParaOAgenteJob).with(nota.id).exactly(:once)

      nota_neutralizada!(nota, 'Não oferecer desconto a este cliente.')
      outra = create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :outgoing,
                               private: true, sender: marina, content: 'prefere a tarde')
      nota_neutralizada!(outra, 'O cliente prefere contato à tarde.')
      expect { described_class.enfileirar(outra) }.not_to have_enqueued_job(Autonomia::Agents::NotaParaOAgenteJob)
    end
  end
end
