require 'rails_helper'

# #3763: quem só vê a caixa lê a parte "Depois de 24 horas" (o estado, sem o QR Code); mudar continua com quem muda a caixa.
RSpec.describe 'WhatsApp Híbrido para quem só vê a caixa', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:membro) { create(:user, account: account, role: :agent) }
  let(:de_fora) { create(:user, account: account, role: :agent) }
  let(:channel) do
    create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', phone_number: '+5511999993846',
                              sync_templates: false, validate_provider_config: false)
  end
  let(:inbox) { channel.inbox }
  let(:client) { instance_double(Waha::Client) }
  let(:base) { "/api/v1/accounts/#{account.id}/whatsapp_hybrid_connections/#{inbox.id}" }

  around do |example|
    with_modified_env(WHATSAPP_HYBRID_ACCOUNT_IDS: account.id.to_s, WAHA_API_URL: 'http://waha.test', WAHA_API_KEY: 'k') { example.run }
  end

  before do
    create(:inbox_member, user: membro, inbox: inbox)
    WhatsappHybrid::Connection.create!(account: account, inbox: inbox, session_name: 'hybrid-5511999993846', status: 'connecting')
    allow(Waha::Client).to receive(:new).and_return(client)
    allow(client).to receive_messages(get_session: { 'status' => 'SCAN_QR_CODE' }, qr_value: { 'value' => 'codigo' },
                                      capping: { 'cappingStatus' => 'NONE' }, timelock: { 'isActive' => false },
                                      list_sessions: [], update_session: {}, stop_session: {}, start_session: {},
                                      logout_session: {}, request_pairing_code: { 'code' => 'AB12' })
  end

  it 'gives the administrator the state with the QR code' do
    get base, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body).to include('status' => 'awaiting_scan', 'qr' => 'codigo')
  end

  it 'gives who only sees the inbox the state, without the QR code and without asking the engine for one' do
    get base, headers: membro.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body).to include('available' => true, 'status' => 'awaiting_scan', 'qr' => nil)
    expect(client).not_to have_received(:qr_value)
  end

  it 'reads for who only sees without scheduling a proxy change, as sending a message reads' do
    manager = instance_double(WhatsappHybrid::SessionManager, refresh!: nil, refresh_timelock!: nil, qr: 'codigo')
    allow(WhatsappHybrid::SessionManager).to receive(:new).and_return(manager)

    get base, headers: membro.create_new_auth_token, as: :json
    expect(manager).to have_received(:refresh!).with(hash_including(sync_proxy: false))

    get base, headers: admin.create_new_auth_token, as: :json
    expect(manager).to have_received(:refresh!).with(hash_including(sync_proxy: true))
  end

  it 'keeps every change with who changes the inbox' do
    pedidos = [[:post, 'connect'], [:patch, ''], [:post, 'request_code'], [:post, 'reconnect'], [:post, 'pause'],
               [:post, 'resume'], [:delete, '']]

    headers = membro.create_new_auth_token
    respostas = pedidos.map do |verbo, acao|
      caminho = acao.empty? ? base : "#{base}/#{acao}"
      public_send(verbo, caminho, params: { routing_enabled: false }, headers: headers, as: :json)
      response.status
    end

    expect(respostas).to all(eq(401))
    expect(client).not_to have_received(:request_pairing_code)
    expect(WhatsappHybrid::Connection.find_by(inbox: inbox).routing_enabled).not_to be(false)
  end

  it 'still refuses who does not see the inbox' do
    get base, headers: de_fora.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unauthorized)
  end
end
