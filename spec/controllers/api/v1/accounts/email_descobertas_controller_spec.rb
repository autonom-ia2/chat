require 'rails_helper'

RSpec.describe 'Email descoberta API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:url) { "/api/v1/accounts/#{account.id}/email_descoberta" }

  it 'answers who can create an inbox' do
    get url, params: { email: 'ana.loja@gmail.com' }, headers: admin.create_new_auth_token

    expect(response).to have_http_status(:success)
    expect(response.parsed_body).to include('situacao' => 'achou', 'provedor' => 'google', 'conta' => 'pessoal')
  end

  describe 'chave_nunca_usada (#3793)' do
    let(:id_da_chave) { 'chave.apps.googleusercontent.com' }

    def descobrir
      get url, params: { email: 'ana.loja@gmail.com' }, headers: admin.create_new_auth_token
      response.parsed_body
    end

    it 'is absent when the account has no key of its own' do
      expect(descobrir).not_to have_key('chave_nunca_usada')
    end

    it 'says the account key never connected an email, without the id or the secret' do
      account.email_oauth_apps.create!(provider: 'google', client_id: id_da_chave, client_secret: SecureRandom.hex(20))

      corpo = descobrir
      expect(corpo['chave_nunca_usada']).to be true
      expect(corpo.to_json).not_to include(id_da_chave)
    end

    it 'is false once an inbox signed in with the key' do
      account.email_oauth_apps.create!(provider: 'google', client_id: id_da_chave, client_secret: SecureRandom.hex(20))
      create(:channel_email, account: account, provider: 'google',
                             provider_config: { 'access_token' => 'x', 'oauth_client_id' => id_da_chave })

      expect(descobrir['chave_nunca_usada']).to be false
    end
  end

  it 'refuses an agent who cannot create an inbox' do
    get url, params: { email: 'ana.loja@gmail.com' }, headers: agent.create_new_auth_token

    expect(response).to have_http_status(:unauthorized)
  end
end
