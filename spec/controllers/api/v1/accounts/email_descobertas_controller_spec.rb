require 'rails_helper'

RSpec.describe 'Email descoberta API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:url) { "/api/v1/accounts/#{account.id}/email_descoberta" }

  it 'answers who can create an inbox' do
    get url, params: { email: 'ana.loja@gmail.com' }, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:success)
    expect(response.parsed_body).to include('situacao' => 'achou', 'provedor' => 'google', 'conta' => 'pessoal')
  end

  it 'refuses an agent who cannot create an inbox' do
    get url, params: { email: 'ana.loja@gmail.com' }, headers: agent.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unauthorized)
  end
end
