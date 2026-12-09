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

  it 'sem a chave de IA da própria conta, não atende' do
    allow(Autonomia::Agents::Voz::Sessao).to receive(:chave).and_return(nil)
    described_class.perform_now(call.id, agent.id)

    expect(Waha::Ligacoes::Ia::Fila).not_to have_received(:pedir_atendimento)
  end

  it 'sem o segredo do áudio das ligações, não atende: atender derrubaria a ligação' do
    with_modified_env(C2Y_CALLS_WS_SECRET: '') { described_class.perform_now(call.id, agent.id) }

    expect(Waha::Ligacoes::Ia::Fila).not_to have_received(:pedir_atendimento)
  end

  it 'não pede com agente de outra conta' do
    described_class.perform_now(call.id, criar_principal(create(:account)).id)

    expect(Waha::Ligacoes::Ia::Fila).not_to have_received(:pedir_atendimento)
  end
end
