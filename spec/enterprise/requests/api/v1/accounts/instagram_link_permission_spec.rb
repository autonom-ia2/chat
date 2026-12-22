require 'rails_helper'

# #4012: com função personalizada, inbox_view vê e leva o link; só inbox_manage muda a mensagem.
RSpec.describe 'Instagram Direct link with a custom role', type: :request do
  let(:account) { create(:account) }
  let(:inbox) { create(:channel_instagram, account: account).inbox }
  let(:url) { "/api/v1/accounts/#{account.id}/inboxes/#{inbox.id}/instagram_link" }

  before do
    account.enable_features!('instagram_portas_de_entrada')
    resultado = Meta::AdsGraphClient::Result.new(ok: true, http_code: 200, data: { 'username' => 'lojaexemplo' })
    allow(Instagram::CommentsClient).to receive(:new).and_return(instance_double(Instagram::CommentsClient, username: resultado))
  end

  def headers_for(permission)
    user = create(:user, account: account, role: :agent)
    role = create(:custom_role, account: account, permissions: [permission])
    user.account_users.find_by(account: account).update!(custom_role: role)
    user.create_new_auth_token
  end

  it 'inbox_view reads and copies, and cannot change', :aggregate_failures do
    headers = headers_for('inbox_view')

    get url, headers: headers, as: :json
    expect(response).to have_http_status(:success)
    post "#{url}/copiado", headers: headers, as: :json
    expect(response).to have_http_status(:no_content)
    put url, params: { mensagem: 'Hi!' }, headers: headers, as: :json
    expect(response).to have_http_status(:unauthorized)
    post "#{url}/trocado", headers: headers, as: :json
    expect(response).to have_http_status(:unauthorized)
  end

  it 'inbox_manage changes the message' do
    put url, params: { mensagem: 'Hi!' }, headers: headers_for('inbox_manage'), as: :json

    expect(response.parsed_body).to include('mensagem' => 'Hi!')
  end
end
