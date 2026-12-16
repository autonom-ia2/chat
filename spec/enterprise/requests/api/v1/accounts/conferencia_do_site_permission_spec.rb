require 'rails_helper'

# #3930: checking the chat code on the website belongs to who edits the inbox, so a custom role needs inbox_manage.
RSpec.describe 'Website code check with a custom role', type: :request do
  let(:account) { create(:account) }
  let(:inbox) { create(:channel_widget, account: account).reload.inbox }
  let(:url) { "/api/v1/accounts/#{account.id}/inboxes/#{inbox.id}/conferencia_do_site" }

  def custom_role_user(*permissions)
    user = create(:user, account: account, role: :agent)
    role = create(:custom_role, account: account, permissions: permissions)
    user.account_users.find_by(account: account).update!(custom_role: role)
    user
  end

  it 'lets inbox_manage ask for it and read it' do
    headers = custom_role_user('inbox_manage').create_new_auth_token

    post url, headers: headers, as: :json
    expect(response.parsed_body).to eq('estado' => 'conferindo')
    get url, headers: headers, as: :json
    expect(response.parsed_body).to eq('estado' => 'conferindo')
  end

  it 'keeps inbox_view and integration_manage out' do
    %w[inbox_view integration_manage].each do |permission|
      post url, headers: custom_role_user(permission).create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
    end
  end
end
