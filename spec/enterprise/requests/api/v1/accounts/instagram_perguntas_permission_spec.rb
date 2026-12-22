require 'rails_helper'

# #4012: com função personalizada, inbox_view confere e lê; só inbox_manage muda o que está no Instagram.
RSpec.describe 'Instagram ready questions with a custom role', type: :request do
  let(:account) { create(:account) }
  let(:inbox) { create(:channel_instagram, account: account).inbox }
  let(:url) { "/api/v1/accounts/#{account.id}/inboxes/#{inbox.id}/instagram_perguntas" }

  before do
    account.enable_features!('instagram_portas_de_entrada')
    resultado = Meta::AdsGraphClient::Result.new(ok: true, http_code: 200, data: { 'data' => [] })
    allow(Instagram::PerguntasClient).to receive(:new).and_return(instance_double(Instagram::PerguntasClient, ler: resultado))
  end

  def headers_for(permission)
    user = create(:user, account: account, role: :agent)
    role = create(:custom_role, account: account, permissions: [permission])
    user.account_users.find_by(account: account).update!(custom_role: role)
    user.create_new_auth_token
  end

  it 'inbox_view reads and cannot write', :aggregate_failures do
    headers = headers_for('inbox_view')

    get url, headers: headers, as: :json
    expect(response).to have_http_status(:success)
    post "#{url}/conferir", headers: headers, as: :json
    expect(response).to have_http_status(:success)
    put url, params: { perguntas: ['Any size?'] }, headers: headers, as: :json
    expect(response).to have_http_status(:unauthorized)
  end

  it 'inbox_manage publishes' do
    put url, params: { perguntas: ['Any size?'] }, headers: headers_for('inbox_manage'), as: :json

    expect(response.parsed_body).to include('estado' => 'publicando')
  end
end
