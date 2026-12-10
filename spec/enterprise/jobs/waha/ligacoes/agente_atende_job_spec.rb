require 'rails_helper'

# #3530 — na hora de atender, a agente confere que a ligação ainda toca e que a conta tem a chave de IA própria.
describe Waha::Ligacoes::AgenteAtendeJob do
  let(:account) { create(:account) }
  # A caixa WAHA de verdade (Channel::Api com provider waha): é por onde a ligação passa em produção.
  let(:inbox) do
    create(:channel_api, account: account, additional_attributes: { 'provider' => 'waha', 'session' => 's1', 'c2y_calls' => true }).inbox
  end
  let(:call) do
    create(:call, account: account, inbox: inbox, conversation: create(:conversation, inbox: inbox, account: account),
                  provider: :waha, provider_call_id: 'C1', status: 'ringing')
  end
  let(:agent) { criar_principal(account) }

  around { |example| with_modified_env(C2Y_CALLS_WS_SECRET: 'x' * 40) { example.run } }

  before do
    allow(Waha::Ligacoes::Ia::Fila).to receive(:pedir_atendimento)
    allow(Autonomia::Agents::Voz::Sessao).to receive(:chave).and_return({ api_key: 'k', source: :hook })
  end

  it 'pede à ponte de voz que atenda' do
    described_class.perform_now(call.id, agent.id)

    expect(Waha::Ligacoes::Ia::Fila).to have_received(:pedir_atendimento).with(call, agent)
  end

  it 'não pede quando a ligação já parou de tocar' do
    call.update!(status: 'no_answer')
    described_class.perform_now(call.id, agent.id)

    expect(Waha::Ligacoes::Ia::Fila).not_to have_received(:pedir_atendimento)
  end

  it 'não pede quando alguém da equipe está atendendo agora' do
    call.update!(meta: { Waha::Ligacoes::Atendimento::RESERVA => { 'ate' => 1.minute.from_now.to_i } })
    described_class.perform_now(call.id, agent.id)

    expect(Waha::Ligacoes::Ia::Fila).not_to have_received(:pedir_atendimento)
  end

  it 'sem a chave de IA da própria conta, não atende e a linha da ligação diz por quê' do
    allow(Autonomia::Agents::Voz::Sessao).to receive(:chave).and_return(nil)
    allow(Waha::Ligacoes::LinhaDaConversa).to receive(:acrescentar!)
    described_class.perform_now(call.id, agent.id)

    expect(Waha::Ligacoes::Ia::Fila).not_to have_received(:pedir_atendimento)
    expect(Waha::Ligacoes::LinhaDaConversa).to have_received(:acrescentar!)
      .with(inbox, 'C1', 'ia_nao_atendeu' => { 'nome' => agent.name, 'motivo' => 'sem_chave', 'agente_id' => agent.id })
  end

  it '"Deixar com Bia" e a hora marcada pedem uma vez só' do
    2.times { described_class.perform_now(call.id, agent.id) }

    expect(Waha::Ligacoes::Ia::Fila).to have_received(:pedir_atendimento).once
  end

  it 'sem o segredo do áudio das ligações, não atende: atender derrubaria a ligação' do
    with_modified_env(C2Y_CALLS_WS_SECRET: '') { described_class.perform_now(call.id, agent.id) }

    expect(Waha::Ligacoes::Ia::Fila).not_to have_received(:pedir_atendimento)
  end

  it 'não pede com agente de outra conta' do
    described_class.perform_now(call.id, criar_principal(create(:account)).id)

    expect(Waha::Ligacoes::Ia::Fila).not_to have_received(:pedir_atendimento)
  end

  # E1 (#3606): "Vou atender no celular" segurou a agente.
  it 'segurada, volta para a fila na hora nova em vez de atender' do
    ate = 15.seconds.from_now.to_i
    call.update!(meta: { Waha::Ligacoes::Ia::Decisao::SEGURA => { 'ate' => ate } })

    expect { described_class.perform_now(call.id, agent.id) }
      .to have_enqueued_job(described_class).with(call.id, agent.id).at(Time.zone.at(ate))
    expect(Waha::Ligacoes::Ia::Fila).not_to have_received(:pedir_atendimento)
  end

  it 'segurada no meio do caminho (entre a primeira conferência e a trava): espera do mesmo jeito' do
    ate = 15.seconds.from_now.to_i
    allow(Autonomia::Agents::Voz::Sessao).to receive(:chave) do
      Call.find(call.id).update!(meta: { Waha::Ligacoes::Ia::Decisao::SEGURA => { 'ate' => ate } })
      { api_key: 'k', source: :hook }
    end

    expect { described_class.perform_now(call.id, agent.id) }
      .to have_enqueued_job(described_class).with(call.id, agent.id).at(Time.zone.at(ate))
    expect(Waha::Ligacoes::Ia::Fila).not_to have_received(:pedir_atendimento)
    expect(call.reload.meta).not_to have_key(described_class::PEDIDA)
  end

  it '"Passar para Bia" (agora) atende mesmo segurada: a pessoa escolheu a agente' do
    call.update!(meta: { Waha::Ligacoes::Ia::Decisao::SEGURA => { 'ate' => 15.seconds.from_now.to_i } })
    described_class.perform_now(call.id, agent.id, agora: true)

    expect(Waha::Ligacoes::Ia::Fila).to have_received(:pedir_atendimento).with(call, agent)
  end
end
