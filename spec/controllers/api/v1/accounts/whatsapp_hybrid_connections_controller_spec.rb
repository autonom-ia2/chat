require 'rails_helper'

RSpec.describe 'WhatsApp Híbrido connections API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:channel) do
    create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', phone_number: '+5511999993846',
                              sync_templates: false, validate_provider_config: false)
  end
  let(:inbox) { channel.inbox }
  let(:client) { instance_double(Waha::Client) }
  let(:base) { "/api/v1/accounts/#{account.id}/whatsapp_hybrid_connections/#{inbox.id}" }
  let(:working) { { 'status' => 'WORKING', 'me' => { 'id' => '5511999993846@c.us' } } }

  around do |example|
    with_modified_env(WHATSAPP_HYBRID_ACCOUNT_IDS: account.id.to_s, WAHA_API_URL: 'http://waha.test', WAHA_API_KEY: 'k') { example.run }
  end

  before do
    allow(Waha::Client).to receive(:new).and_return(client)
    allow(client).to receive(:update_session)
    allow(client).to receive(:capping).and_return({ 'cappingStatus' => 'NONE', 'totalQuota' => -1, 'usedQuota' => 0 })
    allow(client).to receive(:timelock).and_return({ 'enforcementType' => 'DEFAULT', 'isActive' => false, 'timeEnforcementEnds' => nil })
  end

  it 'hides the tab for accounts outside the allowlist' do
    with_modified_env(WHATSAPP_HYBRID_ACCOUNT_IDS: '') do
      get base, headers: admin.create_new_auth_token, as: :json
    end

    expect(response).to have_http_status(:not_found)
  end

  it 'refuses agents' do
    get base, headers: agent.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unauthorized)
  end

  it 'reports not connected before the first connection' do
    get base, headers: admin.create_new_auth_token, as: :json

    expect(response.parsed_body).to include('available' => true, 'connected' => false, 'status' => 'not_connected')
  end

  it 'creates a session without Chatwoot app or webhook and validates the number' do
    allow(client).to receive(:get_session).and_return({}, working)
    allow(client).to receive(:create_session)

    post "#{base}/connect", headers: admin.create_new_auth_token, as: :json

    webhook = hash_including(events: %w[session.status message.ack], hmac: hash_including(:key))
    expected_config = hash_including(ignore: hash_including(groups: true), webhooks: [webhook])
    expect(client).to have_received(:create_session).with('hybrid-5511999993846', start: true, config: expected_config)
    expect(response.parsed_body).to include('connected' => true, 'same_number' => true, 'risk_accepted' => false, 'routing_active' => false)
  end

  # #3451: sem IP livre no plano, a sessão nasce parada e a aba diz que está preparando.
  it 'says it is preparing when the new session waits for an IP' do
    allow(client).to receive(:get_session).and_return({}, { 'status' => 'STOPPED' })
    allow(client).to receive(:create_session)
    assigner = instance_double(WhatsappProxy::Assigner, for: nil, release!: nil, enabled?: true)
    allow(assigner).to receive(:mark_pending!) do |session|
      WhatsappProxy::Assignment.create!(session_name: session, account_id: account.id, pool: 'isp', assigned_at: Time.current)
    end
    allow(WhatsappProxy::Assigner).to receive(:new).and_return(assigner)

    with_modified_env(WHATSAPP_PROXY_ENABLED: 'true') { post "#{base}/connect", headers: admin.create_new_auth_token, as: :json }

    expect(response.parsed_body).to include('connected' => false, 'preparing' => true)
  end

  # #3407: o celular certo não pode aparecer como "outro celular".
  { 'sem o nono dígito' => '551199993846@c.us', 'com o aparelho depois do número' => '5511999993846:12@c.us' }.each do |caso, id|
    it "o mesmo celular, #{caso}, é o número da caixa" do
      allow(client).to receive(:get_session).and_return({}, { 'status' => 'WORKING', 'me' => { 'id' => id } })
      allow(client).to receive(:create_session)

      post "#{base}/connect", headers: admin.create_new_auth_token, as: :json

      expect(response.parsed_body).to include('connected' => true, 'same_number' => true)
    end
  end

  it 'outro celular continua sendo outro celular' do
    allow(client).to receive(:get_session).and_return({}, { 'status' => 'WORKING', 'me' => { 'id' => '5521988887777@c.us' } })
    allow(client).to receive(:create_session)

    post "#{base}/connect", headers: admin.create_new_auth_token, as: :json

    expect(response.parsed_body).to include('connected' => true, 'same_number' => false)
  end

  describe 'the QR code in the tab' do
    before do
      WhatsappHybrid::Connection.create!(account: account, inbox: inbox, session_name: 'hybrid-5511999993846', status: 'connecting')
    end

    # Fora de SCAN_QR_CODE o motor segura o pedido do QR Code por até 10 s, e a tela repete a consulta.
    { 'FAILED' => 'failed', 'STARTING' => 'connecting', 'STOPPED' => 'disconnected' }.each do |remote, status|
      it "is not requested with the session in #{remote}" do
        allow(client).to receive(:get_session).and_return({ 'status' => remote })
        allow(client).to receive(:qr_value)

        get base, headers: admin.create_new_auth_token, as: :json

        expect(response.parsed_body).to include('status' => status, 'qr' => nil)
        expect(client).not_to have_received(:qr_value)
      end
    end

    it 'comes with the session waiting for the scan' do
      allow(client).to receive(:get_session).and_return({ 'status' => 'SCAN_QR_CODE' })
      allow(client).to receive(:qr_value).with('hybrid-5511999993846').and_return({ 'value' => 'codigo' })

      get base, headers: admin.create_new_auth_token, as: :json

      expect(response.parsed_body).to include('status' => 'awaiting_scan', 'qr' => 'codigo')
    end
  end

  # #3388: gravar "desconectado" pararia o roteamento e agendaria o aviso de queda, só porque a aba não conseguiu ver.
  describe 'the tab with an engine that does not answer' do
    let!(:connection) do
      WhatsappHybrid::Connection.create!(account: account, inbox: inbox, session_name: 'hybrid-5511999993846', status: 'connected',
                                         connected_phone: '5511999993846', routing_enabled: true, risk_accepted_at: Time.current)
    end

    def show
      get base, headers: admin.create_new_auth_token, as: :json
    end

    it 'says it could not see the state, writes nothing and asks again only after a few seconds' do
      allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new)
      allow(client).to receive(:get_session).and_raise(Waha::Client::Timeout, 'x')

      expect { 2.times { show } }.not_to(change { connection.reload.attributes })
      expect(response).to have_http_status(:service_unavailable)
      expect(response.parsed_body).to eq('error' => 'engine_unavailable')
      expect(client).to have_received(:get_session).with('hybrid-5511999993846', timeout: 5, max_retries: 0).once
      expect(WhatsappHybrid::DownAlertJob).not_to have_been_enqueued
    end

    it 'waits little for the new conversation quota, and keeps the last one' do
      allow(client).to receive(:get_session).and_return(working)
      allow(client).to receive(:capping).and_raise(Waha::Client::Timeout, 'x')
      show

      expect(response.parsed_body).to include('connected' => true)
      expect(client).to have_received(:capping).with('hybrid-5511999993846', timeout: 5, max_retries: 0)
    end

    it 'still records a session the engine says it does not have' do
      allow(client).to receive(:get_session).and_raise(Waha::Client::NotFound.new('x', status: 404))
      show

      expect(response.parsed_body).to include('status' => 'disconnected', 'connected' => false)
      expect(connection.reload.status).to eq('disconnected')
    end
  end

  # #3407 (H6): conectar e reconectar com o motor sem resposta. Antes, a leitura sem resposta virava "não existe": o pedido criava
  # por cima de uma sessão viva e falhava, ou gravava "desconectado". Agora nada é criado nem gravado, e a aba espera o motor.
  describe 'connect and reconnect with an engine that does not answer' do
    before do
      allow(client).to receive(:get_session).and_raise(Waha::Client::Timeout, 'x')
      allow(client).to receive(:create_session)
      allow(client).to receive(:logout_session)
    end

    it 'connect creates nothing and tells the tab the engine did not answer' do
      post "#{base}/connect", headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:service_unavailable)
      expect(response.parsed_body).to eq('error' => 'engine_unavailable')
      expect(client).not_to have_received(:create_session)
    end

    it 'reconnect logs nobody out and writes nothing' do
      connection = WhatsappHybrid::Connection.create!(account: account, inbox: inbox, session_name: 'hybrid-5511999993846',
                                                      status: 'connected', connected_phone: '5511999993846')

      expect { post "#{base}/reconnect", headers: admin.create_new_auth_token, as: :json }.not_to(change { connection.reload.attributes })
      expect(response).to have_http_status(:service_unavailable)
      expect(response.parsed_body).to eq('error' => 'engine_unavailable')
      expect(client).not_to have_received(:logout_session)
      expect(client).not_to have_received(:create_session)
    end

    it 'an error the engine answered is still the error of the request' do
      allow(client).to receive(:get_session).and_raise(Waha::Client::NotFound.new('x', status: 404))
      allow(client).to receive(:create_session).and_raise(Waha::Client::Error.new('recusou', status: 422))

      post "#{base}/connect", headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body).to eq('error' => 'connect_failed')
    end
  end

  it 'tells the tab when WhatsApp limited new conversations' do
    ends_at = 6.hours.from_now.to_i
    connection = WhatsappHybrid::Connection.create!(account: account, inbox: inbox, session_name: 'hybrid-5511999993846',
                                                    status: 'connected', connected_phone: '5511999993846')
    Redis::Alfred.delete(WhatsappHybrid::Timelock.new(connection).key)
    allow(client).to receive(:get_session).and_return(working)
    allow(client).to receive(:timelock).and_return(
      { 'enforcementType' => 'RESTRICT_ALL_COMPANIONS', 'isActive' => true, 'timeEnforcementEnds' => ends_at }
    )

    get base, headers: admin.create_new_auth_token, as: :json

    expect(response.parsed_body).to include('connected' => true, 'timelock' => { 'active' => true, 'ends_at' => ends_at })
  end

  it 'keeps the tab working when the engine does not answer the limit' do
    connection = WhatsappHybrid::Connection.create!(account: account, inbox: inbox, session_name: 'hybrid-5511999993846',
                                                    status: 'connected', connected_phone: '5511999993846')
    Redis::Alfred.delete(WhatsappHybrid::Timelock.new(connection).key)
    allow(client).to receive(:get_session).and_return(working)
    allow(client).to receive(:timelock).and_raise(Waha::Client::Error, 'WAHA GET -> 500')

    get base, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:success)
    expect(response.parsed_body).to include('connected' => true, 'timelock' => { 'active' => false, 'ends_at' => nil })
  end

  it 'records who accepted the risk and activates routing' do
    WhatsappHybrid::Connection.create!(account: account, inbox: inbox, session_name: 'hybrid-5511999993846',
                                       status: 'connected', connected_phone: '5511999993846')

    patch base, params: { risk_accepted: true }, headers: admin.create_new_auth_token, as: :json

    connection = WhatsappHybrid::Connection.last
    expect(connection.risk_accepted_by_id).to eq(admin.id)
    expect(response.parsed_body).to include('risk_accepted' => true, 'routing_active' => true)
  end

  it 'returns a pairing code for the cloud number' do
    WhatsappHybrid::Connection.create!(account: account, inbox: inbox, session_name: 'hybrid-5511999993846')
    allow(client).to receive(:request_pairing_code).with('hybrid-5511999993846', phone: '5511999993846').and_return({ 'code' => 'AB12-CD34' })

    post "#{base}/request_code", headers: admin.create_new_auth_token, as: :json

    expect(response.parsed_body).to eq('code' => 'AB12-CD34')
  end

  it 'recreates the session on reconnect when the engine lost it' do
    WhatsappHybrid::Connection.create!(account: account, inbox: inbox, session_name: 'hybrid-5511999993846', status: 'disconnected')
    allow(client).to receive(:get_session).and_return({}, {}, { 'status' => 'SCAN_QR_CODE' })
    allow(client).to receive(:create_session)

    post "#{base}/reconnect", headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:success)
    expect(client).to have_received(:create_session)
    expect(WhatsappHybrid::Connection.last.status).to eq('awaiting_scan')
  end

  it 'disconnects, removes the connection and tears the session down in background' do
    WhatsappHybrid::Connection.create!(account: account, inbox: inbox, session_name: 'hybrid-5511999993846')

    expect { delete base, headers: admin.create_new_auth_token, as: :json }
      .to have_enqueued_job(WhatsappHybrid::TeardownSessionJob).with('hybrid-5511999993846')

    expect(response).to have_http_status(:no_content)
    expect(WhatsappHybrid::Connection.count).to eq(0)
  end

  it 'tears the session down when the official inbox is deleted' do
    WhatsappHybrid::Connection.create!(account: account, inbox: inbox, session_name: 'hybrid-5511999993846')
    allow(channel).to receive(:teardown_webhooks)

    expect { inbox.destroy! }.to have_enqueued_job(WhatsappHybrid::TeardownSessionJob).with('hybrid-5511999993846')
    expect(WhatsappHybrid::Connection.count).to eq(0)
  end
end
