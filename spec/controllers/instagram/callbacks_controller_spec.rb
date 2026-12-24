require 'rails_helper'

RSpec.describe Instagram::CallbacksController do
  let(:account) { create(:account) }
  let(:actor) { create(:user, account: account, role: :administrator) }
  let(:state) { controller.generate_instagram_token(account.id, actor_id: actor.id) }
  let(:valid_params) { { code: 'valid_code', state: state } }
  let(:error_params) { { error: 'access_denied', error_description: 'User denied access', state: state } }
  let(:oauth_client) { instance_double(OAuth2::Client) }
  let(:auth_code_object) { instance_double(OAuth2::Strategy::AuthCode) }
  let(:access_token) { instance_double(OAuth2::AccessToken, token: 'test_token') }
  let(:long_lived_token_response) { { 'access_token' => 'long_lived_test_token', 'expires_in' => 5_184_000 } }
  let(:user_details) { { 'username' => 'test_user', 'user_id' => '12345', 'id' => '98765' } }
  let(:exception_tracker) { instance_double(ChatwootExceptionTracker) }

  around do |example|
    with_modified_env('FRONTEND_URL' => 'https://autonomia.example', 'INSTAGRAM_TESTER_AUTOMATION_ENABLED' => 'false') { example.run }
  end

  before do
    account.enable_features!('channel_instagram')
    allow(GlobalConfigService).to receive(:load).and_call_original
    allow(GlobalConfigService).to receive(:load).with('INSTAGRAM_APP_SECRET', nil).and_return('synthetic_secret')
    allow(controller).to receive(:instagram_client).and_return(oauth_client)
    allow(oauth_client).to receive(:auth_code).and_return(auth_code_object)
    allow(controller).to receive(:exchange_for_long_lived_token).and_return(long_lived_token_response)
    allow(controller).to receive(:fetch_instagram_user_details).and_return(user_details)
    allow(ChatwootExceptionTracker).to receive(:new).and_return(exception_tracker)
    allow(exception_tracker).to receive(:capture_exception)

    # Stub the exact request format that's being made
    stub_request(:post, 'https://graph.instagram.com/v22.0/12345/subscribed_apps')
      .with(
        query: { access_token: 'long_lived_test_token', subscribed_fields: %w[messages message_reactions messaging_seen] },
        headers: {
          'Accept' => '*/*',
          'Accept-Encoding' => 'gzip;q=1.0,deflate;q=0.6,identity;q=0.3',
          'User-Agent' => 'Ruby'
        }
      )
      .to_return(status: 200, body: '', headers: {})
  end

  shared_examples 'revalidates OAuth actor' do
    it 'rejects a member removed after the state was issued before exchanging tokens' do
      issued = state
      account.account_users.find_by!(user: actor).destroy!
      expect(auth_code_object).not_to receive(:get_token)
      expect(Channel::Instagram).not_to receive(:create!)
      get :show, params: { code: 'valid_code', state: issued }
      expect(response.location).to include('error_type=forbidden')
    end

    it 'rejects lost inbox_manage after the state was issued before exchanging tokens' do
      issued = state
      account.account_users.find_by!(user: actor).update!(role: :agent)
      expect(auth_code_object).not_to receive(:get_token)
      get :show, params: { code: 'valid_code', state: issued }
      expect(response.location).to include('error_type=forbidden')
    end

    it 'rejects an account suspended after the state was issued before exchanging tokens' do
      issued = state
      account.suspended!
      expect(auth_code_object).not_to receive(:get_token)
      get :show, params: { code: 'valid_code', state: issued }
      expect(response.location).to include('error_type=forbidden')
    end

    it 'rechecks permission after provider requests before creating an inbox' do
      issued = state
      allow(controller).to receive(:fetch_instagram_user_details) do
        account.account_users.find_by!(user: actor).update!(role: :agent)
        user_details
      end
      expect do
        get :show, params: { code: 'valid_code', state: issued }
      end.to not_change(Channel::Instagram, :count).and not_change(Inbox, :count)
      expect(response.location).to include('error_type=forbidden')
    end

    it 'rechecks membership after provider requests before replacing a channel token' do
      channel = create(:channel_instagram, account: account, instagram_id: '12345', access_token: 'old_token')
      issued = state
      allow(controller).to receive(:fetch_instagram_user_details) do
        account.account_users.find_by!(user: actor).destroy!
        user_details
      end
      get :show, params: { code: 'valid_code', state: issued }
      expect(channel.reload.access_token).to eq('old_token')
      expect(response.location).to include('error_type=forbidden')
    end
  end

  describe 'legacy and reauthorization state binding with testers disabled' do
    before do
      allow(auth_code_object).to receive(:get_token).and_return(access_token)
    end

    it_behaves_like 'revalidates OAuth actor'

    it 'rejects replay before exchanging the code a second time' do
      issued = state
      expect(auth_code_object).to receive(:get_token).once.and_return(access_token)
      get :show, params: { code: 'valid_code', state: issued }
      get :show, params: { code: 'valid_code', state: issued }
      expect(response.location).to include('error_type=invalid_selection')
    end

    it 'rejects expired legacy state before exchanging tokens' do
      issued = state
      expect(auth_code_object).not_to receive(:get_token)
      travel 15.minutes + 1.second do
        get :show, params: { code: 'valid_code', state: issued }
        expect(response).to redirect_to('/app')
      end
    end

    it 'rejects legacy in-flight states without security binding and requires restarting OAuth' do
      old_state = JWT.encode({ sub: account.id, iat: Time.current.to_i }, 'synthetic_secret', 'HS256')
      expect(auth_code_object).not_to receive(:get_token)
      get :show, params: { code: 'valid_code', state: old_state }
      expect(response).to redirect_to('/app')
    end

    it 'rejects another stack using the same secret and identifiers before token exchange' do
      issued = state
      expect(auth_code_object).not_to receive(:get_token)
      with_modified_env('FRONTEND_URL' => 'https://hub2you.example') do
        get :show, params: { code: 'valid_code', state: issued }
        expect(response).to redirect_to('/app')
      end
    end

    it 'rejects a cross-account actor before exchanging tokens' do
      other_actor = create(:user, account: create(:account), role: :administrator)
      issued = controller.generate_instagram_token(account.id, actor_id: other_actor.id)
      expect(auth_code_object).not_to receive(:get_token)
      get :show, params: { code: 'valid_code', state: issued }
      expect(response.location).to include('error_type=forbidden')
    end
  end

  describe '#show' do
    context 'when authorization is successful' do
      before do
        allow(auth_code_object).to receive(:get_token).and_return(access_token)
      end

      it 'creates instagram channel and inbox' do
        expect do
          get :show, params: valid_params
        end.to change(Channel::Instagram, :count).by(1).and change(Inbox, :count).by(1)

        expect(Channel::Instagram.last.access_token).to eq('long_lived_test_token')
        expect(Channel::Instagram.last.instagram_id).to eq('12345')
        expect(Channel::Instagram.last.provider_name).to eq('test_user')
        expect(Inbox.last.name).to eq('test_user')

        expect(Inbox.last.channel.reauthorization_required?).to be false
        expect(response).to redirect_to(app_instagram_inbox_agents_url(account_id: account.id, inbox_id: Inbox.last.id))
      end

      it 'grava no histórico quem conectou, que a volta da Meta não traz (#3717)' do
        skip 'o histórico é do Enterprise' unless ChatwootApp.enterprise?

        get :show, params: valid_params

        criacao = Audited::Audit.find_by(auditable: Inbox.last, action: 'create')
        expect(criacao.user).to eq(actor)
        expect(Inbox.last.quem_conectou).to include(nome: actor.available_name, na_equipe: true)
      end

      it 'stores the app-scoped id used by Meta deauthorize and data deletion callbacks' do
        get :show, params: valid_params

        expect(Channel::Instagram.last.app_scoped_user_id).to eq('98765')
      end

      # #2781: o mesmo Instagram já ligado em outra conta não impede ligar nesta; a caixa da outra fica como estava.
      it 'creates the channel when the same Instagram is already connected in another account' do
        other = create(:channel_instagram, instagram_id: '12345', access_token: 'other_token')

        expect do
          get :show, params: valid_params
        end.to change(Channel::Instagram, :count).by(1).and change(Inbox, :count).by(1)

        expect(Channel::Instagram.last.account).to eq(account)
        expect(other.reload.access_token).to eq('other_token')
      end

      # #2406: entrar pelo login do Instagram numa caixa trocada para o login do Facebook a devolve.
      it 'brings a Facebook-login inbox back to the Instagram login' do
        existing = create(:channel_instagram, account: account, instagram_id: '12345', login: 'facebook', page_id: '104000000000001')

        get :show, params: valid_params

        expect(existing.reload).to have_attributes(login: 'instagram', page_id: nil, access_token: 'long_lived_test_token')
      end

      it 'updates existing channel with new token' do
        existing_channel = create(:channel_instagram, account: account, instagram_id: '12345', access_token: 'old_token')
        existing_channel.inbox.update!(name: 'Custom Inbox Name')

        expect do
          get :show, params: valid_params
        end.to not_change(Channel::Instagram, :count).and not_change(Inbox, :count)

        existing_channel.reload
        expect(existing_channel.access_token).to eq('long_lived_test_token')
        expect(existing_channel.instagram_id).to eq('12345')
        expect(existing_channel.provider_name).to eq('test_user')
        expect(existing_channel.app_scoped_user_id).to eq('98765')
        expect(existing_channel.inbox.reload.name).to eq('Custom Inbox Name')
        expect(existing_channel.reauthorization_required?).to be false
      end

      # #3911: a volta diz à tela que o perfil já era canal desta conta.
      it 'volta para a caixa que já existia com ja_era_canal=1' do
        existing_channel = create(:channel_instagram, account: account, instagram_id: '12345', access_token: 'old_token')

        get :show, params: valid_params

        expect(response).to redirect_to(
          app_instagram_inbox_settings_url(account_id: account.id, inbox_id: existing_channel.inbox.id, ja_era_canal: 1)
        )
      end

      it 'canal novo continua indo para os agentes, sem ja_era_canal (#3911)' do
        get :show, params: valid_params

        expect(response).to redirect_to(app_instagram_inbox_agents_url(account_id: account.id, inbox_id: Inbox.last.id))
        expect(response.location).not_to include('ja_era_canal')
      end

      it 'na volta para o onboarding, o perfil que já era canal não muda o caminho (#3911)' do
        create(:channel_instagram, account: account, instagram_id: '12345', access_token: 'old_token')
        onboarding_state = controller.generate_instagram_token(account.id, 'onboarding', actor_id: actor.id)

        get :show, params: { code: 'valid_code', state: onboarding_state }

        expect(response).to redirect_to(app_onboarding_inbox_setup_url(account_id: account.id))
      end
    end

    context 'when user denies authorization' do
      it 'redirects to error page with authorization error details' do
        get :show, params: error_params

        expect(response).to redirect_to(
          app_new_instagram_inbox_url(
            account_id: account.id,
            error_type: 'authorization_error',
            code: 400,
            error_message: 'Authorization was denied'
          )
        )
      end
    end

    context 'when an OAuth error occurs' do
      before do
        oauth_error = OAuth2::Error.new(
          OpenStruct.new(
            body: { error_type: 'OAuthException', code: 400, error_message: 'Invalid OAuth code' }.to_json,
            status: 400
          )
        )
        allow(auth_code_object).to receive(:get_token).and_raise(oauth_error)
      end

      it 'handles OAuth errors and redirects to error page' do
        get :show, params: valid_params

        expected_url = app_new_instagram_inbox_url(
          account_id: account.id,
          error_type: 'OAuthException',
          code: 400,
          error_message: 'instagram_authorization_failed'
        )
        expect(response).to redirect_to(expected_url)
      end
    end

    context 'when a standard error occurs' do
      before do
        allow(auth_code_object).to receive(:get_token).and_raise(StandardError.new('Unknown error'))
      end

      it 'handles standard errors and redirects to error page' do
        get :show, params: valid_params

        expected_url = app_new_instagram_inbox_url(
          account_id: account.id,
          error_type: 'InstagramApiError',
          code: 500,
          error_message: 'instagram_connection_failed'
        )
        expect(response).to redirect_to(expected_url)
      end
    end
  end

  describe 'explicit inbox reauthorization' do
    let(:channel) { create(:channel_instagram, account: account, instagram_id: '12345', access_token: 'old_token') }
    let(:state) { controller.generate_instagram_token(account.id, 'inbox', actor_id: actor.id, inbox: channel.inbox) }

    before do
      account.enable_features!(:instagram_assisted_onboarding)
      allow(auth_code_object).to receive(:get_token).and_return(access_token)
      allow(Instagram::Testers::Configuration).to receive(:new).and_call_original
      allow(Instagram::Testers::Client).to receive(:new).and_call_original
    end

    it 'updates only the signed inbox and preserves its custom name while ON' do
      channel.inbox.update!(name: 'Custom Inbox Name')
      signed_state = state
      with_modified_env('INSTAGRAM_TESTER_AUTOMATION_ENABLED' => 'true') do
        expect do
          get :show, params: { code: 'valid_code', state: signed_state }
        end.to not_change(Channel::Instagram, :count).and not_change(Inbox, :count)
      end
      expect(channel.reload.access_token).to eq('long_lived_test_token')
      expect(channel.inbox.name).to eq('Custom Inbox Name')
      expect(Instagram::Testers::Configuration).not_to have_received(:new)
      expect(Instagram::Testers::Client).not_to have_received(:new)
      expect(response).to redirect_to(app_instagram_inbox_settings_url(account_id: account.id, inbox_id: channel.inbox.id))
    end

    it 'volta para Seus posts quando a reautorização saiu de lá (#2199)' do
      signed_state = controller.generate_instagram_token(account.id, 'meta_ads', actor_id: actor.id, inbox: channel.inbox,
                                                                                 purpose: 'meta_ads_organico')

      get :show, params: { code: 'valid_code', state: signed_state }

      expect(channel.reload.access_token).to eq('long_lived_test_token')
      expect(response).to redirect_to("/app/accounts/#{account.id}/campaigns/meta-ads?aba=organico")
    end

    it 'volta para a página Seus posts quando a reautorização saiu de lá (#2304)' do
      signed_state = controller.generate_instagram_token(account.id, 'meta_ads', actor_id: actor.id, inbox: channel.inbox,
                                                                                 purpose: 'seus_posts')

      get :show, params: { code: 'valid_code', state: signed_state }

      expect(channel.reload.access_token).to eq('long_lived_test_token')
      expect(response).to redirect_to("/app/accounts/#{account.id}/seus-posts?perfil=instagram-#{channel.id}&conexao=ok")
    end

    describe 'a volta para onde a pessoa estava (#4093)' do
      def volta_de(params = { code: 'valid_code' }, **reauth)
        signed_state = controller.generate_instagram_token(account.id, 'meta_ads', actor_id: actor.id, inbox: channel.inbox, **reauth)
        get :show, params: { state: signed_state }.merge(params)
        response.location
      end

      {
        { purpose: 'seus_posts_comentarios' } => 'seus-posts?perfil=instagram-%<canal>s&conexao=%<conexao>s',
        { purpose: 'post_comentarios', post_id: '17912345678901234' } =>
          'seus-posts/17912345678901234?perfil=instagram-%<canal>s&conexao=%<conexao>s',
        { purpose: 'conversa_comentario', conversation_id: '87' } => 'conversations/87?conexao=%<conexao>s',
        { purpose: 'meta_ads_comentarios_instagram', ad_id: '120254710382770416' } =>
          'campaigns/meta-ads?aba=resultado&anuncio=120254710382770416&conexao=%<conexao>s'
      }.each do |reauth, destino|
        it "#{reauth[:purpose]}: volta para a mesma tela quando entra" do
          expect(volta_de(**reauth)).to end_with("/app/accounts/#{account.id}/#{format(destino, canal: channel.id, conexao: 'ok')}")
          expect(channel.reload.access_token).to eq('long_lived_test_token')
        end

        it "#{reauth[:purpose]}: volta para a mesma tela quando desiste, sem trocar o token nem abrir a de nova caixa" do
          expect(volta_de({ error: 'access_denied' }, **reauth))
            .to end_with("/app/accounts/#{account.id}/#{format(destino, canal: channel.id, conexao: 'nao_deu')}")
          expect(channel.reload.access_token).to eq('old_token')
        end
      end

      it 'perfil errado no login: volta para a mesma tela dizendo que não deu, sem trocar o token' do
        user_details['user_id'] = '54321'

        expect(volta_de(purpose: 'conversa_comentario', conversation_id: '87')).to end_with('/conversations/87?conexao=nao_deu')
        expect(channel.reload.access_token).to eq('old_token')
      end

      it 'recusa id que não é só dígitos, faltando ou de outro purpose, sem trocar o token' do
        [{ purpose: 'conversa_comentario' }, { purpose: 'conversa_comentario', conversation_id: '87/../../x' },
         { purpose: 'conversa_comentario', conversation_id: '//exemplo.com' }, { purpose: 'post_comentarios' },
         { purpose: 'post_comentarios', post_id: '17912345678901234', conversation_id: '87' },
         { purpose: 'seus_posts', conversation_id: '87' }].each do |reauth|
          expect(volta_de(**reauth)).to end_with('/app'), reauth.inspect
        end
        expect(channel.reload.access_token).to eq('old_token')
      end

      it 'endereço de volta na URL é ignorado' do
        volta = volta_de({ code: 'valid_code', return_to: 'https://exemplo.com', conversation_id: '99', redirect_uri: 'https://exemplo.com' },
                         purpose: 'conversa_comentario', conversation_id: '87')

        expect(volta).to end_with("/app/accounts/#{account.id}/conversations/87?conexao=ok")
      end

      it 'state forjado ou vencido não troca o token nem leva à conversa' do
        reauth = { actor_id: actor.id, inbox: channel.inbox, purpose: 'conversa_comentario', conversation_id: '87' }
        valido = controller.generate_instagram_token(account.id, 'meta_ads', **reauth)
        conteudo = JWT.decode(valido, 'synthetic_secret', true, algorithm: 'HS256').first
        forjado = JWT.encode(conteudo.merge('conversation_id' => '99'), 'outro_segredo', 'HS256')

        get :show, params: { code: 'valid_code', state: forjado }
        expect(response).to redirect_to('/app')

        travel(16.minutes) { get :show, params: { code: 'valid_code', state: valido } }
        expect(response).to redirect_to('/app')
        expect(channel.reload.access_token).to eq('old_token')
      end

      it 'state de outra conta, para uma caixa que não é dela, não troca o token' do
        outra = create(:account)
        create(:account_user, account: outra, user: actor, role: :administrator)
        signed_state = controller.generate_instagram_token(outra.id, 'meta_ads', actor_id: actor.id, inbox: channel.inbox,
                                                                                 purpose: 'conversa_comentario', conversation_id: '87')

        get :show, params: { code: 'valid_code', state: signed_state }

        expect(channel.reload.access_token).to eq('old_token')
        expect(response.location).not_to include("/accounts/#{account.id}/")
      end

      it 'depois do login, a recusa guardada de "esperando você" sai: a pessoa não lê "falta liberar" de novo' do
        allow(SeusPosts::Leitura).to receive(:esquecer_esperando)

        volta_de(purpose: 'seus_posts_comentarios')

        expect(SeusPosts::Leitura).to have_received(:esquecer_esperando).with(account, channel)
      end
    end

    it 'volta ao anúncio quando a reautorização veio dos comentários (#2196)' do
      signed_state = controller.generate_instagram_token(account.id, 'meta_ads', actor_id: actor.id, inbox: channel.inbox,
                                                                                 purpose: 'meta_ads_comentarios_instagram',
                                                                                 ad_id: '120254710382770416')

      get :show, params: { code: 'valid_code', state: signed_state }

      expect(channel.reload.access_token).to eq('long_lived_test_token')
      expect(response).to redirect_to("/app/accounts/#{account.id}/campaigns/meta-ads?aba=resultado&anuncio=120254710382770416&conexao=ok")
    end

    it 'recusa anúncio de volta que não é só dígitos, sem trocar o token (#2196)' do
      signed_state = controller.generate_instagram_token(account.id, 'meta_ads', actor_id: actor.id, inbox: channel.inbox,
                                                                                 purpose: 'meta_ads_comentarios_instagram',
                                                                                 ad_id: '12?x=1')

      get :show, params: { code: 'valid_code', state: signed_state }

      expect(channel.reload.access_token).to eq('old_token')
      expect(response).to redirect_to('/app')
    end

    it 'recusa anúncio de volta num purpose que não volta a anúncio, sem trocar o token (#2196)' do
      signed_state = controller.generate_instagram_token(account.id, 'meta_ads', actor_id: actor.id, inbox: channel.inbox,
                                                                                 purpose: 'meta_ads_organico', ad_id: '120254710382770416')

      get :show, params: { code: 'valid_code', state: signed_state }

      expect(channel.reload.access_token).to eq('old_token')
      expect(response).to redirect_to('/app')
    end

    it 'volta para o cuidado do anúncio, sem caixa nova (#3492)' do
      signed_state = controller.generate_instagram_token(account.id, 'meta_ads', actor_id: actor.id, inbox: channel.inbox,
                                                                                 purpose: 'cuidado_anuncio', ad_id: '120254710382770416')

      expect { get :show, params: { code: 'valid_code', state: signed_state } }.not_to change(Inbox, :count)

      expect(channel.reload.access_token).to eq('long_lived_test_token')
      expect(response).to redirect_to("/app/accounts/#{account.id}/campaigns/meta-ads/anuncios/120254710382770416/cuidar?conexao=ok")
    end

    it 'volta para o cuidado do post, no perfil da própria caixa (#3492)' do
      signed_state = controller.generate_instagram_token(account.id, 'meta_ads', actor_id: actor.id, inbox: channel.inbox,
                                                                                 purpose: 'cuidado_post', post_id: '17912345678901234')

      expect { get :show, params: { code: 'valid_code', state: signed_state } }.not_to change(Inbox, :count)

      expect(channel.reload.access_token).to eq('long_lived_test_token')
      expect(response).to redirect_to(
        "/app/accounts/#{account.id}/seus-posts/17912345678901234/cuidar?perfil=instagram-#{channel.id}&conexao=ok"
      )
    end

    it 'volta para o cuidado também quando a pessoa cancela no Instagram, sem trocar o token (#3492)' do
      signed_state = controller.generate_instagram_token(account.id, 'meta_ads', actor_id: actor.id, inbox: channel.inbox,
                                                                                 purpose: 'cuidado_anuncio', ad_id: '120254710382770416')

      get :show, params: { error: 'access_denied', state: signed_state }

      expect(channel.reload.access_token).to eq('old_token')
      expect(response).to redirect_to("/app/accounts/#{account.id}/campaigns/meta-ads/anuncios/120254710382770416/cuidar?conexao=nao_deu")
    end

    it 'no cuidado, a caixa do login único volta ao login do Instagram, na mesma caixa (#3492, volta do #2406)' do
      channel.update!(login: 'facebook', page_id: '104000000000001')
      signed_state = controller.generate_instagram_token(account.id, 'meta_ads', actor_id: actor.id, inbox: channel.inbox,
                                                                                 purpose: 'cuidado_anuncio', ad_id: '120254710382770416')
      # A inscrição da criação da caixa não conta: só a da volta.
      WebMock::RequestRegistry.instance.reset!

      expect { get :show, params: { code: 'valid_code', state: signed_state } }.not_to change(Inbox, :count)

      expect(channel.reload).to have_attributes(access_token: 'long_lived_test_token', login: 'instagram', page_id: nil)
      expect(a_request(:post, %r{/subscribed_apps})).to have_been_made.once
      expect(response).to redirect_to("/app/accounts/#{account.id}/campaigns/meta-ads/anuncios/120254710382770416/cuidar?conexao=ok")
    end

    it 'na caixa do login único, a inscrição que falha não desfaz a volta e vai para o rastreador (#3492)' do
      channel.update!(login: 'facebook', page_id: '104000000000001')
      signed_state = controller.generate_instagram_token(account.id, 'meta_ads', actor_id: actor.id, inbox: channel.inbox,
                                                                                 purpose: 'cuidado_anuncio', ad_id: '120254710382770416')
      stub_request(:post, %r{/subscribed_apps}).to_return(status: 500, body: '{}')
      tracker = instance_double(ChatwootExceptionTracker, capture_exception: true)
      allow(ChatwootExceptionTracker).to receive(:new).and_return(tracker)

      get :show, params: { code: 'valid_code', state: signed_state }

      expect(channel.reload).to have_attributes(access_token: 'long_lived_test_token', login: 'instagram')
      expect(ChatwootExceptionTracker).to have_received(:new).with(an_instance_of(Instagram::ConnectionError), account: account)
      expect(response).to redirect_to("/app/accounts/#{account.id}/campaigns/meta-ads/anuncios/120254710382770416/cuidar?conexao=ok")
    end

    it 'no cuidado do post com a caixa apagada no meio do login, volta para Seus posts (#3492)' do
      signed_state = controller.generate_instagram_token(account.id, 'meta_ads', actor_id: actor.id, inbox: channel.inbox,
                                                                                 purpose: 'cuidado_post', post_id: '17912345678901234')
      channel.inbox.destroy!

      get :show, params: { error: 'access_denied', state: signed_state }

      expect(response).to redirect_to("/app/accounts/#{account.id}/seus-posts")
    end

    it 'recusa o cuidado sem o id da volta ou com post num purpose de anúncio, sem trocar o token (#3492)' do
      [{ purpose: 'cuidado_anuncio' }, { purpose: 'cuidado_post' },
       { purpose: 'cuidado_anuncio', ad_id: '120254710382770416', post_id: '17912345678901234' }].each do |reauth|
        signed_state = controller.generate_instagram_token(account.id, 'meta_ads', actor_id: actor.id, inbox: channel.inbox, **reauth)

        get :show, params: { code: 'valid_code', state: signed_state }

        expect(channel.reload.access_token).to eq('old_token')
        expect(response).to redirect_to('/app')
      end
    end

    it 'rejects a different returned Instagram profile without creating or updating a channel' do
      signed_state = state
      user_details['user_id'] = '54321'
      expect(Channel::Instagram).not_to receive(:create!)
      expect do
        get :show, params: { code: 'valid_code', state: signed_state }
      end.to not_change(Channel::Instagram, :count).and not_change(Inbox, :count)
      expect(channel.reload.access_token).to eq('old_token')
      expect(Instagram::Testers::Configuration).not_to have_received(:new)
      expect(Instagram::Testers::Client).not_to have_received(:new)
      expect(response.location).to include('error_type=invalid_selection')
    end

    it 'rejects a changed channel identity under the final write lock' do
      signed_state = state
      allow(controller).to receive(:fetch_instagram_user_details) do
        channel.update!(instagram_id: '54321')
        user_details
      end
      get :show, params: { code: 'valid_code', state: signed_state }
      expect(channel.reload.access_token).to eq('old_token')
      expect(response.location).to include('error_type=invalid_selection')
    end

    it 'rejects the inbox transferred to another account during provider requests' do
      signed_state = state
      foreign_account = create(:account)
      allow(controller).to receive(:fetch_instagram_user_details) do
        channel.inbox.update!(account: foreign_account)
        user_details
      end
      get :show, params: { code: 'valid_code', state: signed_state }
      expect(channel.reload.access_token).to eq('old_token')
      expect(response.location).to include('error_type=invalid_selection')
    end

    it 'rejects an inbox removed after state issuance before exchanging provider tokens' do
      signed_state = state
      channel.inbox.destroy!
      expect(auth_code_object).not_to receive(:get_token)
      get :show, params: { code: 'valid_code', state: signed_state }
      expect(Instagram::Testers::Configuration).not_to have_received(:new)
      expect(Instagram::Testers::Client).not_to have_received(:new)
      expect(response.location).to include('error_type=invalid_selection')
    end

    it 'rejects the inbox removed during provider requests before replacing credentials' do
      signed_state = state
      allow(controller).to receive(:fetch_instagram_user_details) do
        channel.inbox.destroy!
        user_details
      end
      expect(Channel::Instagram).not_to receive(:create!)
      get :show, params: { code: 'valid_code', state: signed_state }
      expect(Channel::Instagram.exists?(channel.id)).to be false
      expect(Instagram::Testers::Configuration).not_to have_received(:new)
      expect(Instagram::Testers::Client).not_to have_received(:new)
      expect(response.location).to include('error_type=invalid_selection')
    end

    it 'revalidates membership before exchanging tokens' do
      signed_state = state
      account.account_users.find_by!(user: actor).destroy!
      expect(auth_code_object).not_to receive(:get_token)
      get :show, params: { code: 'valid_code', state: signed_state }
      expect(Instagram::Testers::Configuration).not_to have_received(:new)
      expect(Instagram::Testers::Client).not_to have_received(:new)
      expect(response.location).to include('error_type=forbidden')
    end
  end

  describe 'selected tester OAuth binding' do
    let(:selection) do
      { 'id' => '17841400000000001', 'username' => 'test_user', 'app_id' => '10001', 'account_id' => account.id.to_s,
        'actor_id' => actor.id.to_s, 'installation' => Instagram::Testers::OauthBinding.installation }
    end
    let(:state) { controller.generate_instagram_token(account.id, actor_id: actor.id, tester_selection: selection) }
    let(:synthetic_session) do
      { cookie: 'synthetic=fixture', user_agent: 'Synthetic Client', user_id: '12345',
        fb_dtsg: 'synthetic-dtsg', lsd: 'synthetic-lsd', jazoest: '1234' }
    end

    around do |example|
      with_modified_env('INSTAGRAM_TESTER_AUTOMATION_ENABLED' => 'true', 'INSTAGRAM_TESTER_ALLOWED_ACCOUNT_IDS' => account.id.to_s,
                        'INSTAGRAM_META_DEVELOPER_APP_ID' => '10001', 'INSTAGRAM_META_BUSINESS_ID' => '10002',
                        'INSTAGRAM_TESTER_APP_NAME' => 'Synthetic app', 'INSTAGRAM_TESTER_ROLES_DOC_ID' => '10003',
                        'INSTAGRAM_TESTER_SESSION_JSON' => synthetic_session.to_json) { example.run }
    end

    before do
      account.enable_features!(:instagram_assisted_onboarding)
      allow(GlobalConfigService).to receive(:load).and_call_original
      allow(GlobalConfigService).to receive(:load).with('INSTAGRAM_APP_SECRET', nil).and_return('synthetic_secret')
      allow(GlobalConfig).to receive(:get_value).and_call_original
      allow(GlobalConfig).to receive(:get_value).with('DISABLE_META_INBOX_CREATION').and_return(false)
      allow(auth_code_object).to receive(:get_token).and_return(access_token)
    end

    it_behaves_like 'revalidates OAuth actor'

    it 'creates the selected profile while keeping all three identifiers distinct' do
      get :show, params: { code: 'valid_code', state: state }
      expect(Channel::Instagram.last.instagram_id).to eq('12345')
      expect(Channel::Instagram.last.app_scoped_user_id).to eq('98765')
      expect(Channel::Instagram.last.provider_name).to eq('test_user')
      expect(response).to redirect_to(app_instagram_inbox_agents_url(account_id: account.id, inbox_id: Inbox.last.id))
    end

    it 'accepts the same selected username with different casing from OAuth' do
      user_details['username'] = 'Test_User'
      get :show, params: { code: 'valid_code', state: state }
      expect(Channel::Instagram.last.instagram_id).to eq('12345')
      expect(response).to redirect_to(app_instagram_inbox_agents_url(account_id: account.id, inbox_id: Inbox.last.id))
    end

    it 'rejects another profile before any channel or inbox writes and webhook subscription' do
      user_details['username'] = 'different_user'
      expect(Channel::Instagram).not_to receive(:create!)
      expect(Channel::Instagram).not_to receive(:find_by)
      expect do
        get :show, params: { code: 'valid_code', state: state }
      end.to not_change(Channel::Instagram, :count).and not_change(Inbox, :count)
      expect(response.location).to include('error_type=invalid_selection')
    end

    it 'does not replace an existing token when the selected username differs' do
      channel = create(:channel_instagram, account: account, instagram_id: '12345', access_token: 'old_token')
      user_details['username'] = 'different_user'
      get :show, params: { code: 'valid_code', state: state }
      expect(channel.reload.access_token).to eq('old_token')
      expect(response.location).to include('error_type=invalid_selection')
    end

    it 'rejects expired or tampered state before exchanging OAuth tokens' do
      signed_state = state
      expect(auth_code_object).not_to receive(:get_token)
      get :show, params: { code: 'valid_code', state: "#{signed_state}tampered" }
      expect(response).to redirect_to('/app')
      travel 15.minutes + 1.second do
        get :show, params: { code: 'valid_code', state: signed_state }
        expect(response).to redirect_to('/app')
      end
    end

    it 'rejects replay before another token exchange or write' do
      signed_state = state
      expect(auth_code_object).to receive(:get_token).once.and_return(access_token)
      get :show, params: { code: 'valid_code', state: signed_state }
      get :show, params: { code: 'valid_code', state: signed_state }
      expect(Channel::Instagram.where(account: account).count).to eq(1)
      expect(response.location).to include('error_type=invalid_selection')
    end

    it 'sanitizes denied authorization' do
      get :show, params: { state: state, error: 'synthetic-error', error_description: 'synthetic-sensitive-description' }
      expect(response.location).to include('error_type=authorization_error')
      expect(response.location).not_to include('synthetic-sensitive-description')
    end

    it 'sanitizes a real truncated token-exchange response before logging, tracking or channel writes' do
      allow(controller).to receive(:exchange_for_long_lived_token).and_call_original
      allow(GlobalConfigService).to receive(:load).with('INSTAGRAM_APP_ID', nil).and_return('synthetic-client')
      marker = 'synthetic-private-response-marker'
      query = { grant_type: 'ig_exchange_token', client_secret: 'synthetic_secret',
                access_token: 'test_token', client_id: 'synthetic-client' }
      stub_request(:get, 'https://graph.instagram.com/access_token').with(query: query)
                                                                    .to_return(status: 200, body: "{\"access_token\":\"#{marker}\"")
      expect(Rails.logger).not_to receive(:error)
      expect(ChatwootExceptionTracker).not_to receive(:new)
      expect do
        get :show, params: { code: 'valid_code', state: state }
      end.to not_change(Channel::Instagram, :count).and not_change(Inbox, :count)
      expect(response.location).to include('error_type=meta_unavailable')
      expect(response.location).not_to include(marker)
    end

    it 'sanitizes provider exceptions for the selected flow' do
      allow(auth_code_object).to receive(:get_token).and_raise(StandardError, 'synthetic-sensitive-provider-data')
      get :show, params: { code: 'valid_code', state: state }
      expect(response.location).to include('error_type=meta_unavailable')
      expect(response.location).not_to include('synthetic-sensitive-provider-data')
    end
  end

  describe 'legacy error privacy' do
    it 'never sends a provider exception or its body to the logger, tracker or redirect' do
      marker = 'synthetic-private-provider-marker'
      provider_error = OAuth2::Error.new(OpenStruct.new(body: { error: marker, access_token: marker }.to_json, status: 400))
      allow(auth_code_object).to receive(:get_token).and_raise(provider_error)
      expect(Rails.logger).to receive(:error).with('Instagram Channel creation Error: instagram_authorization_failed')
      expect(ChatwootExceptionTracker).to receive(:new) do |safe_error|
        expect(safe_error.message).to eq('instagram_authorization_failed')
        expect(safe_error.cause).to be_nil
        exception_tracker
      end
      get :show, params: valid_params
      expect(response.location).not_to include(marker)
    end

    it 'does not echo the denial description into logs or the URL' do
      marker = 'synthetic-private-denial-marker'
      expect(Rails.logger).to receive(:error).with('Instagram Authorization Error: Authorization was denied')
      get :show, params: error_params.merge(error_description: marker)
      expect(response.location).not_to include(marker)
    end
  end
end
