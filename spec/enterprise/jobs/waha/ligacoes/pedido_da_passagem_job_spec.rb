require 'rails_helper'

# #3599: o que a tela pede na passagem e fala com o motor roda aqui, fora do pedido da tela.
describe Waha::Ligacoes::PedidoDaPassagemJob do
  let(:channel) do
    create(:channel_api, webhook_url: 'https://waha.example/webhooks/chatwoot/abc',
                         additional_attributes: { 'provider' => 'waha', 'session' => 's1', 'c2y_calls' => true })
  end
  let(:inbox) { channel.inbox }
  let(:account) { channel.account }
  let(:marina) { create(:user, account: account, role: :agent, name: 'Marina Alves') }
  let(:bruno) { create(:user, account: account, role: :agent, name: 'Bruno Lima') }
  let(:client) do
    instance_double(Waha::Client, c2y_call_hold: {}, c2y_call_resume: {}, c2y_call_handover: {},
                                  c2y_call_audio_url: 'wss://motor/c2y/calls/audio?token=lado')
  end
  let(:motor) do
    instance_double(Waha::Ligacoes::Motor, client: client, sessao: 's1', encerrar: {},
                                           ligacao: { 'id' => 'C1', 'audioAttached' => true, 'sideAttached' => true })
  end
  let(:call) do
    create(:call, account: account, inbox: inbox, conversation: create(:conversation, inbox: inbox, account: account),
                  provider: :waha, provider_call_id: 'C1', status: 'in_progress', accepted_by_agent_id: marina.id,
                  started_at: 1.minute.ago)
  end

  around { |example| with_modified_env(C2Y_CALLS_WS_SECRET: 'x' * 40) { example.run } }

  before do
    [marina, bruno].each { |user| create(:inbox_member, user: user, inbox: inbox) }
    allow(Waha::EngineCapabilities).to receive(:hold_calls?).and_return(true)
    allow(Waha::Ligacoes::Motor).to receive(:new).and_return(motor)
    allow(OnlineStatusTracker).to receive(:get_available_users)
      .and_return({ marina.id.to_s => 'online', bruno.id.to_s => 'online' })
    allow(ActionCable.server).to receive(:broadcast)
    Waha::Ligacoes::Passagem.new(call: call, agent: marina, motor: motor).iniciar(bruno, 'direto')
  end

  def passagem_id
    Waha::Ligacoes::Passagem.de(call.reload).to_h['id']
  end

  it 'cancelar: o cliente volta para quem passou (o resume sai daqui, não do pedido da tela)' do
    described_class.perform_now(call.id, marina.id, 'cancelar', passagem_id)

    expect(client).to have_received(:c2y_call_resume).with(session: 's1', call_id: 'C1')
    expect(passagem_id).to be_nil
  end

  it 'conectou no direto: a troca no motor sai daqui e a ligação passa' do
    Waha::Ligacoes::Passagem.new(call: call, agent: bruno, motor: motor).aceitar

    described_class.perform_now(call.id, bruno.id, 'conectou', passagem_id)

    expect(client).to have_received(:c2y_call_handover)
    expect(call.reload.accepted_by_agent_id).to eq(bruno.id)
  end

  it 'a troca não saiu (o lado extra caiu): o cliente volta para quem passou, sem erro no job' do
    allow(client).to receive(:c2y_call_handover).and_raise(Waha::Client::Error.new('x', status: 409, motivo: 'no_side'))
    Waha::Ligacoes::Passagem.new(call: call, agent: bruno, motor: motor).aceitar

    expect { described_class.perform_now(call.id, bruno.id, 'conectou', passagem_id) }.not_to raise_error
    expect(client).to have_received(:c2y_call_resume)
    expect(call.reload.accepted_by_agent_id).to eq(marina.id)
  end

  it 'o pedido de uma passagem que já acabou não mexe na seguinte' do
    antiga = passagem_id
    Waha::Ligacoes::Passagem.new(call: call, agent: marina).desfazer('cancelou', antiga)
    Waha::Ligacoes::Passagem.new(call: call.reload, agent: marina, motor: motor).iniciar(bruno, 'direto')

    described_class.perform_now(call.id, marina.id, 'cancelar', antiga)

    expect(passagem_id).to be_present
    expect(passagem_id).not_to eq(antiga)
  end

  it 'o conectou de uma passagem que acabou não avança a seguinte, nem para o mesmo colega (conferido sob a trava)' do
    antiga = passagem_id
    Waha::Ligacoes::Passagem.new(call: call, agent: marina).desfazer('cancelou', antiga)
    Waha::Ligacoes::Passagem.new(call: call.reload, agent: marina, motor: motor).iniciar(bruno, 'direto')
    Waha::Ligacoes::Passagem.new(call: call.reload, agent: bruno, motor: motor).aceitar

    described_class.perform_now(call.id, bruno.id, 'conectou', antiga)

    expect(Waha::Ligacoes::Passagem.de(call.reload)).to include('fase' => 'conectando')
    expect(client).not_to have_received(:c2y_call_handover)
  end

  it 'a volta do cliente cortada no meio (conexão caída): segue o resgate, ninguém fica preso na música' do
    allow(client).to receive(:c2y_call_resume).and_raise(Errno::ECONNRESET)

    expect { described_class.perform_now(call.id, marina.id, 'cancelar', passagem_id) }.not_to raise_error
    expect(Waha::Ligacoes::Passagem.de(call.reload)).to include('rodada' => 'quem_passou', 'para' => [marina.id])
  end

  it 'só as ações da passagem' do
    described_class.perform_now(call.id, marina.id, 'venceu', passagem_id)
    expect(passagem_id).to be_present
  end
end
