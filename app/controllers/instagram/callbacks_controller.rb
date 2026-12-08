class Instagram::CallbacksController < ApplicationController
  include InstagramConcern
  include Instagram::IntegrationHelper

  # Fork (upgrade 4.20.1, #3120): no Unified Login path (#16645/#16646, PendingConnection) and no expired-state retry page.
  def show
    @oauth_payload = instagram_token_payload(params[:state])
    return redirect_to '/app' unless @oauth_payload

    @tester_flow = @oauth_payload.key?('tester_selection')
    @account = Instagram::Testers::OauthBinding.claim!(@oauth_payload)
    @tester_selection = @oauth_payload['tester_selection']

    # Check if Instagram redirected with an error (user canceled authorization)
    # See: https://developers.facebook.com/docs/instagram-platform/instagram-api-with-instagram-login/business-login#canceled-authorization
    if params[:error].present?
      handle_authorization_error
      return
    end

    process_successful_authorization
  rescue CustomExceptions::Inbox::LimitExceeded => e
    handle_limit_error(e)
  rescue StandardError => e
    handle_error(e)
  end

  private

  # Process the authorization code and create inbox
  def process_successful_authorization
    @response = instagram_client.auth_code.get_token(
      oauth_code,
      redirect_uri: "#{base_url}/#{provider_name}/callback",
      grant_type: 'authorization_code'
    )

    @long_lived_token_response = exchange_for_long_lived_token(@response.token)
    inbox, already_exists = find_or_create_inbox

    return redirect_to app_onboarding_inbox_setup_url(account_id: account_id) if return_to == 'onboarding'
    return redirect_to meta_ads_return_path(inbox) if return_to == 'meta_ads'

    if already_exists
      redirect_to app_instagram_inbox_settings_url(account_id: account_id, inbox_id: inbox.id)
    else
      redirect_to app_instagram_inbox_agents_url(account_id: account_id, inbox_id: inbox.id)
    end
  end

  # Handle all errors that might occur during authorization
  # https://developers.facebook.com/docs/instagram-platform/instagram-api-with-instagram-login/business-login#sample-rejected-response
  def handle_error(error)
    if @tester_flow || error.is_a?(Instagram::Testers::Error)
      code = error.is_a?(Instagram::Testers::Error) ? error.code : 'meta_unavailable'
      return redirect_to_error_page('error_type' => code, 'code' => 422, 'error_message' => code)
    end

    error_info = extract_error_info(error)
    safe_error = CustomExceptions::InstagramApiError.new(error_info['error_message'], error_info['code'])
    Rails.logger.error("Instagram Channel creation Error: #{safe_error.code}")
    ChatwootExceptionTracker.new(safe_error).capture_exception
    redirect_to_error_page(error_info)
  end

  def handle_limit_error(error)
    redirect_to_error_page(
      'error_type' => error.class.name,
      'code' => Rack::Utils.status_code(error.http_status),
      'error_message' => error.message
    )
  end

  # Extract error details from the exception
  def extract_error_info(error)
    if error.is_a?(OAuth2::Error)
      { 'error_type' => 'OAuthException', 'code' => 400, 'error_message' => 'instagram_authorization_failed' }
    else
      { 'error_type' => 'InstagramApiError', 'code' => 500, 'error_message' => 'instagram_connection_failed' }
    end
  end

  # Handles the case when a user denies permissions or cancels the authorization flow
  # Error parameters are documented at:
  # https://developers.facebook.com/docs/instagram-platform/instagram-api-with-instagram-login/business-login#canceled-authorization
  def handle_authorization_error
    error_info = {
      'error_type' => 'authorization_error',
      'code' => 400,
      'error_message' => 'Authorization was denied'
    }

    Rails.logger.error("Instagram Authorization Error: #{error_info['error_message']}")
    redirect_to_error_page(error_info)
  end

  # Centralized method to redirect to error page with appropriate parameters
  # This ensures consistent error handling across different error scenarios
  # Frontend will handle the error page based on the error_type
  def redirect_to_error_page(error_info)
    volta = cuidado_error_path
    return redirect_to volta if volta

    redirect_to app_new_instagram_inbox_url(
      account_id: account_id,
      error_type: error_info['error_type'],
      code: error_info['code'],
      error_message: error_info['error_message']
    )
  end

  def find_or_create_inbox
    user_details = fetch_instagram_user_details(@long_lived_token_response['access_token'])
    if @tester_selection && Instagram::Testers::Validation.normalize_username(user_details['username']) != @tester_selection.fetch('username')
      raise Instagram::Testers::Error, 'invalid_selection'
    end

    return reauthorize_inbox(user_details) if @oauth_payload.key?('inbox_id')

    @account = Instagram::Testers::OauthBinding.authorize!(@oauth_payload)
    channel_instagram = find_channel_by_instagram_id(user_details['user_id'].to_s)
    channel_exists = channel_instagram.present?

    if channel_instagram
      update_channel(channel_instagram, user_details)
    else
      channel_instagram = create_channel_with_inbox(user_details)
    end

    # reauthorize channel, this code path only triggers when instagram auth is successful
    # reauthorized will also update cache keys for the associated inbox
    channel_instagram.reauthorized!

    [channel_instagram.inbox, channel_exists]
  end

  def find_channel_by_instagram_id(instagram_id)
    Channel::Instagram.find_by(instagram_id: instagram_id, account: account)
  end

  def reauthorize_inbox(user_details)
    account.with_lock do
      @account = Instagram::Testers::OauthBinding.authorize!(@oauth_payload)
      inbox = account.inboxes.lock.find_by(id: @oauth_payload.fetch('inbox_id'), channel_type: 'Channel::Instagram')
      raise Instagram::Testers::Error, 'invalid_selection' unless inbox

      channel = Channel::Instagram.lock.find_by(id: inbox.channel_id, account_id: account.id)
      instagram_id = @oauth_payload.fetch('instagram_id')
      unless channel && channel.instagram_id == instagram_id && user_details['user_id'].to_s == instagram_id
        raise Instagram::Testers::Error, 'invalid_selection'
      end

      update_channel(channel, user_details)
      channel.reauthorized!
      [inbox, true]
    end
  end

  def update_channel(channel_instagram, user_details)
    expires_at = Time.current + @long_lived_token_response['expires_in'].seconds

    # Entrar pelo login do Instagram numa caixa trocada para o login do Facebook (#2406) a devolve ao login do Instagram.
    channel_instagram.update!(
      login: 'instagram',
      page_id: nil,
      access_token: @long_lived_token_response['access_token'],
      expires_at: expires_at,
      provider_name: user_details['username'],
      app_scoped_user_id: user_details['id'].to_s
    )

    channel_instagram
  end

  def create_channel_with_inbox(user_details)
    ActiveRecord::Base.transaction do
      expires_at = Time.current + @long_lived_token_response['expires_in'].seconds

      channel_instagram = Channel::Instagram.create!(
        access_token: @long_lived_token_response['access_token'],
        instagram_id: user_details['user_id'].to_s,
        app_scoped_user_id: user_details['id'].to_s,
        account: account,
        expires_at: expires_at,
        provider_name: user_details['username']
      )

      account.inboxes.create!(
        account: account,
        channel: channel_instagram,
        name: user_details['username']
      )

      channel_instagram
    end
  end

  def account_id
    @oauth_payload&.fetch('sub')
  end

  # Reautorização que saiu de Anúncios da Meta (#2199/#2196) ou de Seus posts (#2304): volta para a tela e a aba do
  # purpose, da lista fixa, e ao anúncio quando houver (`ad_id`, só dígitos, conferido no state por
  # Instagram::Testers::OauthBinding).
  # #3492: o caminho e a aba podem levar o anúncio e o post (conferidos no state) e o canal da caixa reautorizada
  # (`%<ad_id>s`…): o perfil de Seus posts é `instagram-<id do canal>`. No cuidado, `conexao=` diz à tela se deu certo.
  def meta_ads_return_path(inbox, conexao: 'ok')
    purpose = REAUTH_PURPOSES[@oauth_payload['purpose']].to_h
    ids = { ad_id: @oauth_payload['ad_id'], post_id: @oauth_payload['post_id'], canal_id: inbox.channel_id }
    path = format(purpose.fetch(:return_path, 'campaigns/meta-ads'), ids)
    ["/app/accounts/#{account_id}/#{path}", meta_ads_return_query(purpose, ids, conexao)].compact.join('?')
  end

  def meta_ads_return_query(purpose, ids, conexao)
    query = [purpose[:return_query] && format(purpose[:return_query], ids)]
    query << "anuncio=#{ids[:ad_id]}" if ids[:ad_id] && !purpose[:return_path]
    query << "conexao=#{conexao}" if purpose[:cuidado]
    query.compact.join('&').presence
  end

  # #3492: a reconexão que saiu do cuidado volta para ele também quando não deu (cancelou, entrou com outro @, a Meta
  # falhou), com `conexao=nao_deu`: a tela diz o que fazer. O state já foi conferido (assinatura e ids).
  def cuidado_error_path
    return unless @oauth_payload && return_to == 'meta_ads' && REAUTH_PURPOSES.dig(@oauth_payload['purpose'], :cuidado)

    inbox = Inbox.find_by(id: @oauth_payload['inbox_id'], account_id: account_id)
    inbox && meta_ads_return_path(inbox, conexao: 'nao_deu')
  end

  def return_to
    @oauth_payload['return_to']
  end

  def oauth_code
    params[:code]
  end

  def account
    @account ||= Account.find(account_id)
  end

  def provider_name
    'instagram'
  end
end
