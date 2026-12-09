require 'rails_helper'

describe Waha::Ligacoes::FimDoToqueJob do
  let(:channel) do
    create(:channel_api, webhook_url: 'https://waha.example/webhooks/chatwoot/abc',
                         additional_attributes: { 'provider' => 'waha', 'session' => 's1', 'c2y_calls' => true })
  end
  let(:inbox) { channel.inbox }
  let(:account) { channel.account }

  before { allow(ActionCable.server).to receive(:broadcast) }

  def ligacao(call_id, tocando_ha:, meta: {})
    create(:call, account: account, inbox: inbox, conversation: create(:conversation, inbox: inbox, account: account),
                  provider: :waha, provider_call_id: call_id, status: 'ringing', meta: meta, created_at: tocando_ha.ago)
  end

  it 'fecha como perdida a ligação que passou do toque do motor e avisa o fim' do
    esquecida = ligacao('C1', tocando_ha: 4.minutes)

    described_class.perform_now

    expect(esquecida.reload).to have_attributes(status: 'no_answer', end_reason: 'ringing_timeout')
    expect(esquecida.conversation.reload.additional_attributes).to include('call_status' => 'no-answer')
    expect(ActionCable.server).to have_received(:broadcast).with(anything, hash_including(event: 'voice_call.ended')).at_least(:once)
  end

  it 'não mexe na que ainda está no tempo do toque nem na que alguém está atendendo agora' do
    recente = ligacao('C2', tocando_ha: 1.minute)
    atendendo = ligacao('C3', tocando_ha: 4.minutes, meta: { 'atendendo' => { 'agente_id' => 1, 'ate' => 10.seconds.from_now.to_i } })

    described_class.perform_now

    expect(recente.reload.status).to eq('ringing')
    expect(atendendo.reload.status).to eq('ringing')
  end

  # #3509: a ligação feita que ficou "chamando" sem o aviso do fim não prende o atendente.
  it 'fecha a ligação feita esquecida chamando e põe na linha que o cliente não atendeu' do
    agente = create(:user, account: account, role: :agent, name: 'Marina Alves')
    feita = create(:call, account: account, inbox: inbox, conversation: create(:conversation, inbox: inbox, account: account),
                          provider: :waha, provider_call_id: 'C9', direction: :outgoing, status: 'ringing',
                          accepted_by_agent: agente, created_at: 4.minutes.ago)
    linha = Waha::Ligacoes::LinhaDeSaida.criar!(feita, agente)

    described_class.perform_now

    expect(feita.reload).to have_attributes(status: 'no_answer', end_reason: 'ringing_timeout')
    expect(linha.reload.content_attributes['waha_call_summary']).to include('outcome' => 'missed', 'motivo' => 'nao_atendeu')
  end
end
