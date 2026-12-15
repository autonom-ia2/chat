class Api::V1::Accounts::CallbacksController < Api::V1::Accounts::BaseController
  class PageTokenMismatch < StandardError; end

  # Fork (upgrade 4.20.1, #3120): upstream #16525 makes connecting Facebook admin-only (check_admin_authorization?).
  # Neutralized (Issue #3126): the gates below already ask admin or the custom-role key, as before.
  # Registering a page creates a Facebook inbox (inbox_manage); reauthorizing swaps the page token of a live inbox
  # (integration_manage); listing the pages serves both. Admin always (#2027).
  before_action -> { check_permission_granted!('inbox_manage') }, only: [:register_facebook_page]
  before_action -> { check_permission_granted!('integration_manage') }, only: [:reauthorize_page]
  before_action :check_can_connect_pages, only: [:facebook_pages]
  before_action :inbox, only: [:reauthorize_page]

  def register_facebook_page
    page_access_token = params[:page_access_token]
    page_id = params[:page_id]
    # A mesma Página em outra conta pode (#2781); nesta, ela já é canal e a tela diz isso (#3911).
    return render_page_error('pagina_ja_conectada') if page_already_connected?(page_id)

    ActiveRecord::Base.transaction do
      facebook_channel = create_facebook_inbox
      raise PageTokenMismatch unless page_token_for_page?(page_access_token, page_id)

      sync_page_details(page_access_token, facebook_channel)
    end
    # Fora da transação: a foto da Página que não entra na fila não desfaz um canal já criado (#3911).
    set_avatar(@facebook_inbox, page_id)
  rescue CustomExceptions::Inbox::LimitExceeded => e
    render_error_response(e)
  rescue PageTokenMismatch
    render_could_not_create_error('Page access token does not belong to the page')
  rescue Koala::Facebook::ServerError, Faraday::Error
    render json: { error: 'Could not reach Facebook. Please try again.' }, status: :service_unavailable
  rescue StandardError => e
    ChatwootExceptionTracker.new(e).capture_exception
    Rails.logger.error "Error in register_facebook_page: #{e.message}"
    # Duas abas ao mesmo tempo: a segunda perde no índice único e diz que a Página já é canal, não que não criou.
    render_page_error(page_already_connected?(params[:page_id]) ? 'pagina_ja_conectada' : 'nao_criou')
  end

  def facebook_pages
    pages = []
    fb_pages = fb_object.get_connections('me', 'accounts')
    pages.concat(fb_pages)
    while fb_pages.respond_to?(:next_page) && (next_page = fb_pages.next_page)
      fb_pages = next_page
      pages.concat(fb_pages)
    end
    @page_details = mark_already_existing_facebook_pages(pages)
  end

  def sync_page_details(page_access_token, facebook_channel)
    page_details = Facebook::PageDetailsService.new(access_token: page_access_token).perform
    facebook_channel.update(page_details.compact)
  rescue StandardError => e
    Rails.logger.error "Error in sync_page_details: #{e.message}"
  end

  # get params[:inbox_id], current_account. params[:omniauth_token]
  def reauthorize_page
    if @inbox&.facebook?
      fb_page_id = @inbox.channel.page_id
      page_details = fb_object.get_connections('me', 'accounts')

      if (page_detail = (page_details || []).detect { |page| fb_page_id == page['id'] })
        update_fb_page(fb_page_id, page_detail['access_token'])
        render and return
      end
    end

    head :unprocessable_entity
  end

  private

  def inbox
    @inbox = Current.account.inboxes.find_by(id: params[:inbox_id])
  end

  # Sem isto, a falha virava 500 sem motivo (o jbuilder quebrava sem a caixa); a tela da Página diz o porquê (#3911).
  def page_already_connected?(page_id)
    Current.account.facebook_pages.exists?(page_id: page_id)
  end

  def render_page_error(error_code)
    render json: { error_code: error_code }, status: :unprocessable_entity
  end

  def update_fb_page(fb_page_id, access_token)
    fb_page = get_fb_page(fb_page_id)
    ActiveRecord::Base.transaction do
      fb_page&.update!(user_access_token: @user_access_token, page_access_token: access_token)
      sync_page_details(access_token, fb_page)
      fb_page&.reauthorized!
    rescue StandardError => e
      ChatwootExceptionTracker.new(e).capture_exception
      Rails.logger.error "Error in update_fb_page: #{e.message}"
    end
  end

  def create_facebook_inbox
    facebook_channel = Current.account.facebook_pages.create!(
      page_id: params[:page_id], user_access_token: params[:user_access_token],
      page_access_token: params[:page_access_token]
    )
    @facebook_inbox = Current.account.inboxes.create!(name: params[:inbox_name], channel: facebook_channel)
    facebook_channel
  end

  def page_token_for_page?(page_access_token, page_id)
    return false if page_access_token.blank? || page_id.blank?

    Koala::Facebook::API.new(page_access_token).get_object('me', { fields: 'id' })&.dig('id') == page_id.to_s
  rescue Koala::Facebook::ServerError
    raise
  rescue Koala::Facebook::APIError
    false
  end

  def get_fb_page(fb_page_id)
    Current.account.facebook_pages.find_by(page_id: fb_page_id)
  end

  def check_can_connect_pages
    return if %w[inbox_manage integration_manage].any? { |key| Current.account_user&.permission_granted?(key) }

    raise Pundit::NotAuthorizedError
  end

  def fb_object
    @user_access_token = long_lived_token(params[:omniauth_token])
    Koala::Facebook::API.new(@user_access_token)
  end

  def long_lived_token(omniauth_token)
    koala = Koala::Facebook::OAuth.new(GlobalConfigService.load('FB_APP_ID', ''), GlobalConfigService.load('FB_APP_SECRET', ''))
    koala.exchange_access_token_info(omniauth_token)['access_token']
  rescue StandardError => e
    Rails.logger.error "Error in long_lived_token: #{e.message}"
  end

  def mark_already_existing_facebook_pages(data)
    return [] if data.empty?

    data.inject([]) do |result, page_detail|
      page_detail[:exists] = Current.account.facebook_pages.exists?(page_id: page_detail['id'])
      result << page_detail
    end
  end

  def set_avatar(facebook_inbox, page_id)
    avatar_url = "https://graph.facebook.com/#{page_id}/picture?type=large"
    Avatar::AvatarFromUrlJob.perform_later(facebook_inbox, avatar_url)
  rescue StandardError => e
    ChatwootExceptionTracker.new(e).capture_exception
    Rails.logger.error "Error in register_facebook_page avatar: #{e.message}"
  end
end
