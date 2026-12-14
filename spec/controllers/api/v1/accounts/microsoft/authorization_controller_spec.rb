require 'rails_helper'

RSpec.describe 'Microsoft Authorization API', type: :request do
  let(:account) { create(:account) }

  describe 'POST /api/v1/accounts/{account.id}/microsoft/authorization' do
    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        post "/api/v1/accounts/#{account.id}/microsoft/authorization"

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      let(:agent) { create(:user, account: account, role: :agent) }
      let(:administrator) { create(:user, account: account, role: :administrator) }

      it 'returns unathorized for agent' do
        post "/api/v1/accounts/#{account.id}/microsoft/authorization",
             headers: agent.create_new_auth_token,
             as: :json

        expect(response).to have_http_status(:unauthorized)
      end

      it 'explains that the account has no Microsoft key yet' do
        post "/api/v1/accounts/#{account.id}/microsoft/authorization", headers: administrator.create_new_auth_token, as: :json

        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.parsed_body['error']).to eq('sem_chave_da_conta')
      end

      it 'creates a new authorization and returns the redirect url' do
        account.email_oauth_apps.create!(provider: 'microsoft', client_id: SecureRandom.uuid, client_secret: SecureRandom.hex(20))
        with_modified_env CRM_CALENDAR_MEETINGS_ENABLED: 'false' do
          post "/api/v1/accounts/#{account.id}/microsoft/authorization",
               headers: administrator.create_new_auth_token,
               as: :json

          expect(response).to have_http_status(:success)

          # Validate URL components
          url = response.parsed_body['url']
          uri = URI.parse(url)
          params = CGI.parse(uri.query)

          expect(url).to start_with('https://login.microsoftonline.com/common/oauth2/v2.0/authorize')
          expected_scope = [
            'offline_access https://outlook.office.com/IMAP.AccessAsUser.All ' \
            'https://graph.microsoft.com/Mail.Send https://graph.microsoft.com/Mail.ReadWrite openid profile email ' \
            'https://graph.microsoft.com/Calendars.ReadWrite'
          ]
          expect(params['scope']).to eq(expected_scope)
          expect(params['redirect_uri']).to eq(["#{ENV.fetch('FRONTEND_URL', 'http://localhost:3000')}/microsoft/callback"])
          expect(params['prompt']).to eq(['select_account'])

          # #3793: o state novo leva a conta.
          expect(EmailOauth::Estado.ler(params['state'].first)).to include('account_id' => account.id)
        end
      end

      # #3794: quem recebe o aviso da caixa parada (integration_manage) entra de novo nela, sem precisar de inbox_manage.
      it 'lets whoever manages integrations sign in again on an existing mailbox, but not connect a new one' do
        account.email_oauth_apps.create!(provider: 'microsoft', client_id: SecureRandom.uuid, client_secret: SecureRandom.hex(20))
        caixa = create(:channel_email, :microsoft_email, account: account)
        integrador = create(:user, account: account, role: :agent)
        funcao = create(:custom_role, account: account, permissions: ['integration_manage'])
        integrador.account_users.find_by!(account: account).update!(custom_role: funcao)

        post "/api/v1/accounts/#{account.id}/microsoft/authorization",
             headers: integrador.create_new_auth_token, params: { email: caixa.email, inbox_id: caixa.inbox.id }, as: :json
        expect(response).to have_http_status(:success)

        post "/api/v1/accounts/#{account.id}/microsoft/authorization", headers: integrador.create_new_auth_token, as: :json
        expect(response).to have_http_status(:unauthorized)
      end

      # #3793 (PR 5): o link da aprovação do administrador, no tenant da chave, só com os escopos de recurso.
      it 'returns the admin consent url when asked for the approval' do
        account.email_oauth_apps.create!(
          provider: 'microsoft', client_id: 'c1d2e3f4-1111-2222-3333-444455556666', client_secret: SecureRandom.hex(20),
          tenant_id: 'a1b2c3d4-1111-2222-3333-444455556666'
        )

        post "/api/v1/accounts/#{account.id}/microsoft/authorization",
             headers: administrator.create_new_auth_token, params: { aprovacao: true }, as: :json

        expect(response).to have_http_status(:success)
        uri = URI.parse(response.parsed_body['url'])
        params = CGI.parse(uri.query)
        expect("#{uri.scheme}://#{uri.host}#{uri.path}")
          .to eq('https://login.microsoftonline.com/a1b2c3d4-1111-2222-3333-444455556666/v2.0/adminconsent')
        expect(params['client_id']).to eq(['c1d2e3f4-1111-2222-3333-444455556666'])
        expect(params['scope'].first.split).to all(start_with('https://'))
        expect(params['redirect_uri']).to eq(["#{ENV.fetch('FRONTEND_URL', 'http://localhost:3000')}/microsoft/callback"])
        expect(EmailOauth::Estado.ler(params['state'].first)).to include('account_id' => account.id)
      end

      it 'builds the authorize url on the tenant-specific endpoint when the account app has a tenant_id' do
        account.email_oauth_apps.create!(
          provider: 'microsoft', client_id: SecureRandom.uuid, client_secret: SecureRandom.hex(20),
          tenant_id: 'a1b2c3d4-1111-2222-3333-444455556666'
        )

        post "/api/v1/accounts/#{account.id}/microsoft/authorization",
             headers: administrator.create_new_auth_token,
             as: :json

        expect(response).to have_http_status(:success)
        expect(response.parsed_body['url'])
          .to start_with('https://login.microsoftonline.com/a1b2c3d4-1111-2222-3333-444455556666/oauth2/v2.0/authorize')
      end
    end
  end
end
