require 'rails_helper'

RSpec.describe 'WAHA Calls API (#3502)', type: :request do
  let(:channel) do
    create(:channel_api, webhook_url: 'https://waha.example/webhooks/chatwoot/abc',
                         additional_attributes: { 'provider' => 'waha', 'session' => 's1' })
  end
  let(:inbox) { channel.inbox }
  let(:account) { channel.account }
  # O painel mostra o available_name (display_name primeiro); a factory sorteia um display_name.
  let(:agent) do
    create(:user, account: account, role: :agent, name: 'Marina Alves', display_name: 'Marina Alves', email: 'marina@example.com')
  end
  let(:colega) { create(:user, account: account, role: :agent, name: 'Ana Souza') }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
  let(:call) do
    create(:call, account: account, inbox: inbox, conversation: conversation, provider: :waha, provider_call_id: 'C1', status: 'ringing')
  end
  let(:motor) do
    instance_double(Waha::Ligacoes::Motor, aceitar: {}, recusar: {}, encerrar: {}, endereco_do_audio: 'wss://motor/c2y/calls/audio?token=t')
  end
  let(:base) { "/api/v1/accounts/#{account.id}/waha_calls" }

  around { |example| with_modified_env(C2Y_CALLS_WS_SECRET: 'x' * 40) { example.run } }

  before do
    account.enable_features!('ligacoes_no_painel')
    create(:inbox_member, user: agent, inbox: inbox)
    create(:inbox_member, user: colega, inbox: inbox)
    allow(Waha::Ligacoes::Motor).to receive(:new).and_return(motor)
    allow(ActionCable.server).to receive(:broadcast)
  end

  it 'conta sem a flag ligacoes_no_painel: as rotas não existem' do
    account.disable_features!('ligacoes_no_painel')

    post "#{base}/#{call.id}/accept", headers: agent.create_new_auth_token, as: :json

    expect(response).to have_http_status(:not_found)
    expect(motor).not_to have_received(:aceitar)
  end

  it 'atende e devolve o endereço do áudio; o segundo recebe 409 com quem atendeu' do
    post "#{base}/#{call.id}/accept", headers: agent.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body).to include('audio_url' => 'wss://motor/c2y/calls/audio?token=t')

    post "#{base}/#{call.id}/accept", headers: colega.create_new_auth_token, as: :json

    expect(response).to have_http_status(:conflict)
    expect(response.parsed_body).to include('error' => 'already_accepted', 'accepted_by_agent_name' => 'Marina Alves')
  end

  it 'devolve a ligação em curso de quem recarregou a página' do
    get "#{base}/ativa", headers: agent.create_new_auth_token, as: :json
    expect(response).to have_http_status(:no_content)

    call.update!(status: 'in_progress', accepted_by_agent: agent, started_at: Time.current)
    get "#{base}/ativa", headers: agent.create_new_auth_token, as: :json

    expect(response.parsed_body).to include('id' => call.id, 'call_id' => 'C1', 'provider' => 'waha',
                                            'conversation_display_id' => conversation.display_id)
  end

  it 'a chave da caixa é só de quem gerencia a caixa' do
    get "#{base}/chave", params: { inbox_id: inbox.id }, headers: agent.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unauthorized)
  end

  it 'liga a chave no motor e marca a caixa; recusa sem estragar nada' do
    client = instance_double(Waha::Client)
    allow(motor).to receive_messages(atende_ligacoes?: true, sessao: 's1', client: client)
    allow(client).to receive(:get_session).and_return(
      { 'status' => 'WORKING', 'config' => { 'proxy' => { 'server' => 'p' } } },
      { 'status' => 'WORKING', 'config' => { 'proxy' => { 'server' => 'p' }, 'c2yCalls' => { 'enabled' => true } } }
    )
    allow(client).to receive(:update_session)

    patch "#{base}/chave", params: { inbox_id: inbox.id, ligada: true }, headers: admin.create_new_auth_token, as: :json

    expect(response.parsed_body).to eq('disponivel' => true, 'ligada' => true)
    expect(client).to have_received(:update_session)
      .with('s1', config: { 'proxy' => { 'server' => 'p' }, 'c2yCalls' => { 'enabled' => true } })
    expect(channel.reload.additional_attributes['c2y_calls']).to be(true)

    allow(client).to receive(:get_session).and_return({ 'status' => 'SCAN_QR_CODE', 'config' => {} })
    patch "#{base}/chave", params: { inbox_id: inbox.id, ligada: false }, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unprocessable_entity)
    expect(channel.reload.additional_attributes['c2y_calls']).to be(true)
  end
end
