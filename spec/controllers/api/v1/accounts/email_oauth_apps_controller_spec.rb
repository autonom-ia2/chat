require 'rails_helper'

# D11 (#3793): a validade do segredo da Microsoft entra junto com a chave e volta na leitura.
RSpec.describe 'Email OAuth apps API', type: :request do
  let(:account) { create(:account) }
  let(:administrator) { create(:user, account: account, role: :administrator) }
  let(:caminho) { "/api/v1/accounts/#{account.id}/email_oauth_apps/microsoft" }

  it 'saves the secret expiry with the key and returns it, never the secret' do
    put caminho, headers: administrator.create_new_auth_token,
                 params: { client_id: SecureRandom.uuid, client_secret: 's3gr3d0', segredo_vence_em: '2028-12-12' }, as: :json
    expect(response).to have_http_status(:success)

    get caminho, headers: administrator.create_new_auth_token
    expect(response.parsed_body).to include('segredo_vence_em' => '2028-12-12')
    expect(response.body).not_to include('s3gr3d0')
  end

  it 'refuses an expiry that is not a date' do
    put caminho, headers: administrator.create_new_auth_token,
                 params: { client_id: SecureRandom.uuid, client_secret: 's3gr3d0', segredo_vence_em: 'amanhã' }, as: :json

    expect(response).to have_http_status(:unprocessable_entity)
  end
end
