require 'rails_helper'

# #3606: o job da nota neutralizada. Tenta de novo só por uns minutos; esgotado, registra e grava a falha, e a nota
# fica de fora até ser editada (o modelo não é chamado a cada turno).
RSpec.describe Autonomia::Agents::NotaParaOAgenteJob do
  let(:account) { conta_da_fase2 }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
  let(:nota) do
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :outgoing, private: true,
                     sender: create(:user, account: account, role: :agent), content: 'prefere a tarde, é chato')
  end
  let(:cliente) { instance_double(Crm::Ai::ResponsesClient) }

  around { |example| with_modified_env(AUTONOMIA_AGENTS_ENABLED: 'true') { example.run } }

  before do
    agente_que_le_notas!(inbox)
    allow(Crm::Ai::CredentialResolver).to receive(:new).and_return(instance_double(Crm::Ai::CredentialResolver, resolve: 'chave'))
    allow(Crm::Ai::ResponsesClient).to receive(:new).and_return(cliente)
  end

  def origem = Autonomia::Agents::NotaParaOAgente.origem(nota)

  it 'neutraliza a nota; já em dia, não chama o modelo de novo' do
    allow(cliente).to receive(:create).and_return(text: { tipo: 'fato', fato: 'O cliente prefere contato à tarde.' }.to_json)

    2.times { described_class.perform_now(nota.id, origem) }

    expect(Autonomia::Agents::NotaParaOAgente.fato(nota.reload)).to eq('O cliente prefere contato à tarde.')
    expect(cliente).to have_received(:create).once
  end

  it 'a caixa sem agente que lê as notas (a opção desligada, o padrão): não chama o modelo' do
    allow(cliente).to receive(:create)
    Autonomia::Agents::Agent.find_each { |agente| agente.update!(config: agente.config.merge(Autonomia::Agents::Agent::NOTAS_DA_EQUIPE => false)) }

    described_class.perform_now(nota.id, origem)

    expect(cliente).not_to have_received(:create)
  end

  it 'o job de uma versão que já foi editada não chama o modelo' do
    allow(cliente).to receive(:create)
    velha = origem
    nota.update!(content: 'prefere de manhã')

    described_class.perform_now(nota.id, velha)

    expect(cliente).not_to have_received(:create)
  end

  it 'o provedor falha até esgotar: registra no log e no rastreador e grava a falha, sem entrar a nota' do
    allow(cliente).to receive(:create).and_raise(Crm::Ai::ResponsesClient::Error, 'fora do ar')
    rastreador = instance_double(ChatwootExceptionTracker, capture_exception: true)
    allow(ChatwootExceptionTracker).to receive(:new).and_return(rastreador)

    # Só este job: a nota (e a conversa, que enfileira o avatar do contato) é criada antes, fora do bloco.
    versao = origem
    perform_enqueued_jobs(only: described_class) { described_class.perform_later(nota.id, versao) }

    expect(cliente).to have_received(:create).exactly(3).times
    expect(rastreador).to have_received(:capture_exception)
    expect(nota.reload.content_attributes.dig(Autonomia::Agents::NotaParaOAgente::CHAVE, 'falhou')).to be(true)
    expect(Autonomia::Agents::NotaParaOAgente.em_dia?(nota)).to be(true)
    expect(Autonomia::Agents::NotaParaOAgente.fato(nota)).to be_nil
  end

  it 'sem chave de IA na conta: descarta sem gravar nada' do
    allow(Crm::Ai::CredentialResolver).to receive(:new).and_return(instance_double(Crm::Ai::CredentialResolver, resolve: nil))

    expect { described_class.perform_now(nota.id, origem) }.not_to raise_error
    expect(nota.reload.content_attributes).not_to have_key(Autonomia::Agents::NotaParaOAgente::CHAVE)
  end
end
