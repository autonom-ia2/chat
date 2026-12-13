require 'rails_helper'

RSpec.describe 'Google::CallbacksController', type: :request do
  let(:account) { create(:account) }
  let(:code) { SecureRandom.hex(10) }
  let(:email) { Faker::Internet.email }
  let(:state) { account.to_sgid(expires_in: 15.minutes).to_s }

  describe 'GET /google/callback' do
    # Estes casos conferem o resto do retorno; o navegador que pediu o login é conferido no fim do arquivo.
    before { allow(EmailOauth::Estado).to receive(:do_mesmo_navegador?).and_return(true) }

    let(:response_body_success) do
      { id_token: JWT.encode({ email: email, name: 'test' }, nil, 'none'), access_token: SecureRandom.hex(10), token_type: 'Bearer',
        refresh_token: SecureRandom.hex(10), scope: gmail_scope }
    end

    let(:response_body_success_without_name) do
      { id_token: JWT.encode({ email: email }, nil, 'none'), access_token: SecureRandom.hex(10), token_type: 'Bearer',
        refresh_token: SecureRandom.hex(10), scope: gmail_scope }
    end

    let(:gmail_scope) { 'openid https://www.googleapis.com/auth/userinfo.email https://mail.google.com/' }

    def stub_token(body)
      stub_request(:post, 'https://accounts.google.com/o/oauth2/token')
        .to_return(status: 200, body: body.to_json, headers: { 'Content-Type' => 'application/json' })
    end

    def novo_estado(**dados)
      EmailOauth::Estado.gerar(account: account, pode_trocar: true, **dados)
    end

    it 'creates inboxes if authentication is successful' do
      stub_request(:post, 'https://accounts.google.com/o/oauth2/token')
        .with(body: { 'code' => code, 'grant_type' => 'authorization_code',
                      'redirect_uri' => "#{ENV.fetch('FRONTEND_URL', 'http://localhost:3000')}/google/callback" })
        .to_return(status: 200, body: response_body_success.to_json, headers: { 'Content-Type' => 'application/json' })

      get google_callback_url, params: { code: code, state: state }

      expect(response).to redirect_to app_email_inbox_agents_url(account_id: account.id, inbox_id: account.inboxes.last.id)
      expect(account.inboxes.count).to be 1
      inbox = account.inboxes.last
      expect(inbox.name).to eq 'test'
      expect(inbox.channel.reload.provider_config.keys).to include('access_token', 'refresh_token', 'expires_on')
      expect(inbox.channel.reload.provider_config['access_token']).to eq response_body_success[:access_token]
      expect(inbox.channel.imap_address).to eq 'imap.gmail.com'
    end

    it 'updates inbox channel config if inbox exists with imap_login and authentication is successful' do
      channel_email = create(:channel_email, account: account, imap_login: email)
      inbox = channel_email.inbox
      expect(inbox.channel.provider_config).to eq({})

      stub_request(:post, 'https://accounts.google.com/o/oauth2/token')
        .with(body: { 'code' => code, 'grant_type' => 'authorization_code',
                      'redirect_uri' => "#{ENV.fetch('FRONTEND_URL', 'http://localhost:3000')}/google/callback" })
        .to_return(status: 200, body: response_body_success.to_json, headers: { 'Content-Type' => 'application/json' })

      get google_callback_url, params: { code: code, state: state }

      expect(response).to redirect_to app_email_inbox_settings_url(account_id: account.id, inbox_id: inbox.id)
      expect(account.inboxes.count).to be 1
      expect(inbox.channel.reload.provider_config.keys).to include('access_token', 'refresh_token', 'expires_on')
      expect(inbox.channel.reload.provider_config['access_token']).to eq response_body_success[:access_token]
      expect(inbox.channel.imap_address).to eq 'imap.gmail.com'
    end

    # #3793: quem toca em Cancelar na tela do Google volta com o código, e a tela diz o que fazer.
    it 'takes the person back to the screen with access_denied when the consent is refused' do
      get google_callback_url, params: { error: 'access_denied', state: state }

      expect(response).to redirect_to("/app/accounts/#{account.id}/settings/inboxes/new?oauth_error=access_denied")
      expect(account.inboxes.count).to eq 0
    end

    it 'keeps in the inbox which key of the account connected it' do
      account.email_oauth_apps.create!(provider: 'google', client_id: 'chave.apps.googleusercontent.com', client_secret: SecureRandom.hex(20))
      stub_token(response_body_success)

      get google_callback_url, params: { code: code, state: state }

      expect(account.inboxes.last.channel.provider_config['oauth_client_id']).to eq 'chave.apps.googleusercontent.com'
    end

    it 'creates inboxes with fallback_name when account name is not present in id_token' do
      stub_request(:post, 'https://accounts.google.com/o/oauth2/token')
        .with(body: { 'code' => code, 'grant_type' => 'authorization_code',
                      'redirect_uri' => "#{ENV.fetch('FRONTEND_URL', 'http://localhost:3000')}/google/callback" })
        .to_return(status: 200, body: response_body_success_without_name.to_json, headers: { 'Content-Type' => 'application/json' })

      get google_callback_url, params: { code: code, state: state }

      expect(response).to redirect_to app_email_inbox_agents_url(account_id: account.id, inbox_id: account.inboxes.last.id)
      expect(account.inboxes.count).to be 1
      inbox = account.inboxes.last
      expect(inbox.name).to eq email.split('@').first.parameterize.titleize
    end

    it 'redirects to the inbox settings page with an error code when the token exchange fails' do
      stub_request(:post, 'https://accounts.google.com/o/oauth2/token')
        .with(body: { 'code' => code, 'grant_type' => 'authorization_code',
                      'redirect_uri' => "#{ENV.fetch('FRONTEND_URL', 'http://localhost:3000')}/google/callback" })
        .to_return(status: 401)

      get google_callback_url, params: { code: code, state: state }

      expect(response).to redirect_to("/app/accounts/#{account.id}/settings/inboxes/new?oauth_error=token_exchange_failed")
    end

    # #3793 — o login certo.
    context 'when the login is checked before saving' do
      let(:erro) { "/app/accounts/#{account.id}/settings/inboxes/new?oauth_error=" }

      it 'refuses a Gmail login without the mail permission' do
        stub_token(response_body_success.merge(scope: 'openid https://www.googleapis.com/auth/calendar'))

        get google_callback_url, params: { code: code, state: novo_estado }

        expect(response).to redirect_to("#{erro}gmail_sem_permissao")
        expect(account.inboxes.count).to eq(0)
      end

      it 'refuses a login with another account than the typed email' do
        stub_token(response_body_success)

        get google_callback_url, params: { code: code, state: novo_estado(email: 'contato@exemplo.com') }

        expect(response).to redirect_to("#{erro}conta_diferente")
        expect(account.inboxes.count).to eq(0)
      end

      it 'accepts the typed email in any case' do
        stub_token(response_body_success)

        get google_callback_url, params: { code: code, state: novo_estado(email: email.upcase, return_to: 'onboarding') }

        expect(response).to redirect_to(app_onboarding_inbox_setup_url(account_id: account.id))
        expect(account.inboxes.count).to eq(1)
      end

      it 'reconnects the inbox named in the state, and only with its account', :aggregate_failures do
        canal = create(:channel_email, account: account, email: 'caixa@exemplo.com', imap_login: email)
        stub_token(response_body_success)

        get google_callback_url, params: { code: code, state: novo_estado(inbox: canal.inbox) }
        expect(response).to redirect_to app_email_inbox_settings_url(account_id: account.id, inbox_id: canal.inbox.id)
        expect(canal.reload.provider).to eq('google')

        outro = create(:channel_email, account: account, email: 'outra@exemplo.com')
        get google_callback_url, params: { code: code, state: novo_estado(inbox: outro.inbox) }
        expect(response).to redirect_to("#{erro}conta_diferente")
        expect(outro.reload.provider).to be_nil
      end

      it 'saves nothing when the reconnected inbox was deleted during the login', :aggregate_failures do
        canal = create(:channel_email, account: account, email: 'caixa@exemplo.com', imap_login: email)
        estado = novo_estado(inbox: canal.inbox)
        canal.inbox.destroy!
        outra = create(:channel_email, account: account, email: email)
        stub_token(response_body_success)

        expect { get google_callback_url, params: { code: code, state: estado } }.not_to change(Inbox, :count)
        expect(response).to redirect_to("#{erro}caixa_nao_existe")
        expect(outra.reload.provider).to be_nil
      end

      it 'does not take the typed email as an identity of the reconnected inbox' do
        canal = create(:channel_email, account: account, email: 'caixa@exemplo.com')
        stub_token(response_body_success)

        get google_callback_url, params: { code: code, state: novo_estado(inbox: canal.inbox, email: email) }

        expect(response).to redirect_to("#{erro}conta_diferente")
        expect(canal.reload.provider).to be_nil
      end

      it 'refuses to replace the key of an existing inbox without the integration permission' do
        canal = create(:channel_email, account: account, email: email)
        stub_token(response_body_success)

        get google_callback_url, params: { code: code, state: EmailOauth::Estado.gerar(account: account) }

        expect(response).to redirect_to("#{erro}sem_permissao_para_trocar&caixa=#{canal.inbox.id}")
        expect(canal.reload.provider).to be_nil
      end

      it 'explains when the email is already an inbox of another account' do
        create(:channel_email, account: create(:account), email: email)
        stub_token(response_body_success)

        get google_callback_url, params: { code: code, state: novo_estado }

        expect(response).to redirect_to("#{erro}email_ja_conectado")
      end
    end
  end

  # O retorno só vale no navegador que pediu o login (o código do `state` está na sessão dele).
  describe 'GET /google/callback, from the browser that started the login' do
    let(:administrador) { create(:user, account: account, role: :administrator) }
    let(:volta) { "/app/accounts/#{account.id}/settings/inboxes/new?oauth_error=" }

    before do
      allow(EmailOauth::Estado).to receive(:do_mesmo_navegador?).and_call_original
      account.email_oauth_apps.create!(provider: 'google', client_id: SecureRandom.uuid, client_secret: SecureRandom.hex(20))
      stub_request(:post, 'https://accounts.google.com/o/oauth2/token').to_return(
        status: 200, headers: { 'Content-Type' => 'application/json' },
        body: { id_token: JWT.encode({ email: email, name: 'test' }, nil, 'none'), access_token: SecureRandom.hex(10),
                token_type: 'Bearer', refresh_token: SecureRandom.hex(10),
                scope: 'openid https://www.googleapis.com/auth/userinfo.email https://mail.google.com/' }.to_json
      )
    end

    # Pelo caminho, não pela URL completa: o login e o retorno precisam do mesmo endereço para a sessão ir junto.
    def iniciar_login
      post "/api/v1/accounts/#{account.id}/google/authorization", headers: administrador.create_new_auth_token,
                                                                  params: { email: email }, as: :json
      CGI.parse(URI.parse(response.parsed_body['url']).query)['state'].first
    end

    it 'saves the inbox when the login returns to the same browser, once' do
      estado = iniciar_login

      expect { get '/google/callback', params: { code: code, state: estado } }.to change(Inbox, :count).by(1)
      get '/google/callback', params: { code: code, state: estado }
      expect(response).to redirect_to("#{volta}login_expirou")
    end

    it 'keeps both logins when two tabs start one at the same time' do
      estados = [iniciar_login, iniciar_login]

      estados.each do |estado|
        get '/google/callback', params: { code: code, state: estado }
        expect(response.location).not_to include('login_expirou')
      end
    end

    it 'saves nothing when the code was already used by another return' do
      estado = iniciar_login
      allow(Rails.cache).to receive(:write).and_call_original
      allow(Rails.cache).to receive(:write).with(start_with('email_oauth_usado:'), any_args).and_return(false)

      expect { get '/google/callback', params: { code: code, state: estado } }.not_to change(Inbox, :count)
      expect(response).to redirect_to("#{volta}login_expirou")
    end

    it 'saves nothing when the login returns to another browser' do
      estado = iniciar_login
      reset!

      expect { get '/google/callback', params: { code: code, state: estado } }.not_to change(Inbox, :count)
      expect(response).to redirect_to("#{volta}login_expirou")
    end

    it 'asks to log in again with a state from before this change' do
      expect { get '/google/callback', params: { code: code, state: state } }.not_to change(Inbox, :count)
      expect(response).to redirect_to("#{volta}login_expirou")
    end
  end
end
