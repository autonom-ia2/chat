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

  # #3793: a chave só conta como pronta depois que uma caixa entrou com ela.
  describe 'caixas_com_a_chave' do
    let(:caminho_google) { "/api/v1/accounts/#{account.id}/email_oauth_apps/google" }
    let(:id_da_chave) { 'chave.apps.googleusercontent.com' }

    before { account.email_oauth_apps.create!(provider: 'google', client_id: id_da_chave, client_secret: SecureRandom.hex(20)) }

    def caixa(provider:, config:)
      create(:channel_email, account: account, provider: provider, provider_config: config)
    end

    def caixas_com_a_chave
      get caminho_google, headers: administrator.create_new_auth_token
      response.parsed_body['caixas_com_a_chave']
    end

    it 'is zero for a key saved and never used' do
      caixa(provider: 'microsoft', config: { access_token: 'x' })
      caixa(provider: 'google', config: {})

      expect(caixas_com_a_chave).to eq 0
    end

    it 'counts the inboxes connected with this key, and the ones from before the inbox kept the key' do
      caixa(provider: 'google', config: { access_token: 'x', oauth_client_id: id_da_chave })
      caixa(provider: 'google', config: { access_token: 'x' })
      caixa(provider: 'google', config: { access_token: 'x', oauth_client_id: 'outra.apps.googleusercontent.com' })

      expect(caixas_com_a_chave).to eq 2
      expect(response.parsed_body['nomes_das_caixas'].size).to eq 2
      expect(response.parsed_body['chave_salva_em']).to eq Time.zone.today.iso8601
    end

    it 'does not count the inboxes of the old key after the key is changed' do
      legada = caixa(provider: 'google', config: { access_token: 'x' })

      put caminho_google, headers: administrator.create_new_auth_token,
                          params: { client_id: 'nova.apps.googleusercontent.com', client_secret: SecureRandom.hex(20) }, as: :json

      expect(caixas_com_a_chave).to eq 0
      expect(legada.reload.provider_config).to include('access_token' => 'x', 'oauth_client_id' => id_da_chave)
    end

    it 'does not count inboxes of another account' do
      create(:channel_email, provider: 'google', provider_config: { access_token: 'x', oauth_client_id: id_da_chave })

      expect(caixas_com_a_chave).to eq 0
    end
  end
end
