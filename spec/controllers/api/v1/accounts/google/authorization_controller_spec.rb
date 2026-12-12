require 'rails_helper'

RSpec.describe 'Google Authorization API', type: :request do
  let(:account) { create(:account) }

  describe 'POST /api/v1/accounts/{account.id}/google/authorization' do
    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        post "/api/v1/accounts/#{account.id}/google/authorization"

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      let(:agent) { create(:user, account: account, role: :agent) }
      let(:administrator) { create(:user, account: account, role: :administrator) }

      it 'returns unathorized for agent' do
        post "/api/v1/accounts/#{account.id}/google/authorization",
             headers: agent.create_new_auth_token,
             params: { email: administrator.email },
             as: :json

        expect(response).to have_http_status(:unauthorized)
      end

      def criar_chave
        account.email_oauth_apps.create!(provider: 'google', client_id: SecureRandom.uuid, client_secret: SecureRandom.hex(20))
      end

      it 'creates a new authorization and returns the redirect url' do
        criar_chave
        post "/api/v1/accounts/#{account.id}/google/authorization",
             headers: administrator.create_new_auth_token,
             params: { email: administrator.email },
             as: :json

        expect(response).to have_http_status(:success)

        # Validate URL components
        url = response.parsed_body['url']
        uri = URI.parse(url)
        params = CGI.parse(uri.query)

        expect(url).to start_with('https://accounts.google.com/o/oauth2/auth')
        expect(params['scope']).to eq(
          ['email profile https://mail.google.com/ https://www.googleapis.com/auth/calendar']
        )
        expect(params['redirect_uri']).to eq(["#{ENV.fetch('FRONTEND_URL', 'http://localhost:3000')}/google/callback"])

        # #3793: o state leva a conta e o e-mail digitado; o e-mail vai como sugestão de conta no Google.
        expect(EmailOauth::Estado.ler(params['state'].first)).to include('account_id' => account.id, 'email' => administrator.email)
        expect(params['login_hint']).to eq([administrator.email])
      end

      it 'explains that the account has no Google key yet' do
        post "/api/v1/accounts/#{account.id}/google/authorization",
             headers: administrator.create_new_auth_token, params: { email: administrator.email }, as: :json

        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.parsed_body['error']).to eq('sem_chave_da_conta')
      end

      it 'puts the reconnected inbox in the state, only for an inbox of the account', :aggregate_failures do
        criar_chave
        canal = create(:channel_email, account: account)

        post "/api/v1/accounts/#{account.id}/google/authorization",
             headers: administrator.create_new_auth_token, params: { email: canal.email, inbox_id: canal.inbox.id }, as: :json
        state = CGI.parse(URI.parse(response.parsed_body['url']).query)['state'].first
        expect(EmailOauth::Estado.ler(state)).to include('inbox_id' => canal.inbox.id)

        de_fora = create(:channel_email)
        post "/api/v1/accounts/#{account.id}/google/authorization",
             headers: administrator.create_new_auth_token, params: { inbox_id: de_fora.inbox.id }, as: :json
        expect(response).to have_http_status(:not_found)
      end
    end
  end
end
