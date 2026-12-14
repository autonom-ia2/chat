require 'rails_helper'

# #3451: a caixa existe, mas a sessão só liga quando houver IP da Webshare. As telas dizem que está preparando, sem botão.
RSpec.describe 'WAHA inbox waiting for an IP', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:channel) { create(:channel_api, account: account, additional_attributes: { 'provider' => 'waha', 'session' => 'sessao-teste' }) }
  let(:inbox) { channel.inbox }
  let(:client) { instance_double(Waha::Client, qr_value: {}) }

  around { |example| with_modified_env(WHATSAPP_PROXY_ENABLED: 'true') { example.run } }

  before do
    allow(Waha::Client).to receive(:new).and_return(client)
    allow(client).to receive(:list_apps).with('sessao-teste', timeout: 3, max_retries: 0).and_return([])
    WhatsappProxy::Assignment.create!(session_name: 'sessao-teste', account_id: account.id, pool: 'datacenter', assigned_at: Time.current)
  end

  it 'answers preparing on the connection screen, with no QR code' do
    allow(client).to receive(:get_session).and_return({ 'status' => 'STOPPED' })

    get "/api/v1/accounts/#{account.id}/waha_inboxes/#{inbox.id}/connection", headers: admin.create_new_auth_token, as: :json

    expect(response.parsed_body).to include('status' => 'preparing', 'connected' => false, 'qr' => nil)
    expect(client).not_to have_received(:qr_value)
  end

  it 'answers preparing on the inbox status, without the reconnect path' do
    allow(client).to receive(:get_session).and_return({ 'status' => 'STOPPED' })

    get "/api/v1/accounts/#{account.id}/waha_inboxes/#{inbox.id}/status", headers: admin.create_new_auth_token, as: :json

    expect(response.parsed_body).to include('status' => 'preparing', 'connected' => false)
    expect(response.parsed_body).not_to have_key('reconnect_via')
  end

  it 'still answers preparing when the engine does not answer, so the screen offers no QR button' do
    allow(client).to receive(:get_session).and_raise(Waha::Client::Error, 'timeout')

    get "/api/v1/accounts/#{account.id}/waha_inboxes/#{inbox.id}/connection", headers: admin.create_new_auth_token, as: :json

    expect(response.parsed_body).to include('status' => 'preparing', 'qr' => nil)
  end

  it 'answers preparing when the session check cannot reach the engine' do
    allow(client).to receive(:list_apps).and_raise(Waha::Client::Error, 'timeout')

    get "/api/v1/accounts/#{account.id}/waha_inboxes/#{inbox.id}/connection", headers: admin.create_new_auth_token, as: :json

    expect(response.parsed_body).to include('status' => 'preparing', 'connected' => false)
  end

  it 'keeps the missing session as disconnected, so the button rebuilds it' do
    allow(client).to receive(:get_session).and_raise(Waha::Client::NotFound.new('404', status: 404))

    get "/api/v1/accounts/#{account.id}/waha_inboxes/#{inbox.id}/connection", headers: admin.create_new_auth_token, as: :json

    expect(response.parsed_body).to include('status' => 'disconnected', 'session_missing' => true)
  end
end
