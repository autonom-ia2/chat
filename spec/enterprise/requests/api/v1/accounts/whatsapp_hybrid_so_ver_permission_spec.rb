require 'rails_helper'

# #3763: a função com Caixas de entrada em Ver (inbox_view) lê a parte "Depois de 24 horas" de qualquer caixa da conta, sem
# o QR Code e sem mudar nada; com Gerenciar (inbox_manage), muda e recebe o QR Code.
RSpec.describe 'WhatsApp Híbrido com função personalizada', type: :request do
  let(:account) { create(:account) }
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
    WhatsappHybrid::Connection.create!(account: account, inbox: inbox, session_name: 'hybrid-5511999993846', status: 'connecting')
    allow(Waha::Client).to receive(:new).and_return(client)
    allow(client).to receive_messages(get_session: { 'status' => 'SCAN_QR_CODE' }, qr_value: { 'value' => 'codigo' },
                                      capping: { 'cappingStatus' => 'NONE' }, timelock: { 'isActive' => false },
                                      list_sessions: [], update_session: {})
  end

  def pessoa_com(*permissoes)
    user = create(:user, account: account, role: :agent)
    user.account_users.find_by(account: account).update!(custom_role: create(:custom_role, account: account, permissions: permissoes))
    user
  end

  it '`inbox_view` sem ser membro lê o estado, sem o QR Code, e não muda nada' do
    pessoa = pessoa_com('inbox_view')

    get base, headers: pessoa.create_new_auth_token, as: :json
    expect(response).to have_http_status(:ok)
    expect(response.parsed_body).to include('status' => 'awaiting_scan', 'qr' => nil)

    patch base, params: { routing_enabled: false }, headers: pessoa.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unauthorized)
    expect(client).not_to have_received(:qr_value)
  end

  it '`inbox_manage` lê com o QR Code e muda' do
    pessoa = pessoa_com('inbox_manage')

    get base, headers: pessoa.create_new_auth_token, as: :json
    expect(response.parsed_body).to include('qr' => 'codigo')

    patch base, params: { routing_enabled: false }, headers: pessoa.create_new_auth_token, as: :json
    expect(response).to have_http_status(:ok)
  end

  it 'função sem caixas continua sem ver a parte' do
    get base, headers: pessoa_com('conversation_manage').create_new_auth_token, as: :json

    expect(response).to have_http_status(:unauthorized)
  end
end
