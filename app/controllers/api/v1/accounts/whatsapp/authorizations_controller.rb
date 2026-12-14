class Api::V1::Accounts::Whatsapp::AuthorizationsController < Api::V1::Accounts::BaseController
  # Fork (upgrade 4.20.1, #3120): upstream #16525 makes connecting WhatsApp admin-only (check_admin_authorization?).
  # Neutralized (Issue #3126): the gate below already asks admin or the custom-role key, as before.
  before_action :ensure_embedded_signup_enabled
  # Connecting a new number creates an inbox (inbox_manage); reauthorizing a live one swaps its credentials
  # (integration_manage). Admin always (#452, #2027).
  before_action -> { check_permission_granted!(params[:inbox_id].present? ? 'integration_manage' : 'inbox_manage') }
  before_action :fetch_and_validate_inbox, if: -> { params[:inbox_id].present? }

  # POST /api/v1/accounts/:account_id/whatsapp/authorization
  # Handles both initial authorization and reauthorization
  # If inbox_id is present in params, it performs reauthorization
  def create
    validate_embedded_signup_params!
    channel = process_embedded_signup
    render_success_response(channel.inbox)
  rescue CustomExceptions::Inbox::LimitExceeded => e
    render_error_response(e)
  rescue Whatsapp::ChannelCreationService::PhoneNumberTaken => e
    render_phone_number_taken(e)
  rescue StandardError => e
    render_embedded_signup_error(e)
  end

  private

  def ensure_embedded_signup_enabled
    return if params[:inbox_id].present?
    return unless ChatwootApp.chatwoot_cloud?
    return if Current.account.feature_enabled?('whatsapp_embedded_signup_inbox_creation')

    raise Pundit::NotAuthorizedError
  end

  def process_embedded_signup
    service = Whatsapp::EmbeddedSignupService.new(
      account: Current.account,
      params: signup_params,
      inbox_id: params[:inbox_id]
    )
    service.perform
  end

  # #3829: messaging_account_ids is Embedded Signup v5's name for waba_id (EmbeddedSignupService.waba_id_from).
  def signup_params
    params.permit(:code, :business_id, :waba_id, :phone_number_id, :is_coexistence, :signup_event, :signup_version,
                  messaging_account_ids: []).to_h.symbolize_keys
  end

  def fetch_and_validate_inbox
    @inbox = Current.account.inboxes.find(params[:inbox_id])
    validate_reauthorization_required
  end

  def validate_reauthorization_required
    return if @inbox.channel.reauthorization_required? || can_reconfigure_channel?

    render json: {
      success: false,
      message: I18n.t('inbox.reauthorization.not_required')
    }, status: :unprocessable_entity
  end

  def can_reconfigure_channel?
    channel = @inbox.channel
    channel.provider == 'whatsapp_cloud'
  end

  def render_success_response(inbox)
    response = {
      success: true,
      id: inbox.id,
      name: inbox.name,
      channel_type: 'whatsapp'
    }
    response[:message] = I18n.t('inbox.reauthorization.success') if params[:inbox_id].present?
    render json: response
  end

  def render_embedded_signup_error(error)
    Rails.logger.error "[WHATSAPP AUTHORIZATION] Embedded signup error: #{error.message}"
    Rails.logger.error error.backtrace.join("\n")
    render json: {
      success: false,
      error: error.message
    }, status: :unprocessable_entity
  end

  # #3651: same body as any signup error, plus a code and the number, so the panel says which channel problem it is.
  def render_phone_number_taken(error)
    Rails.logger.info "[WHATSAPP AUTHORIZATION] Embedded signup refused: number already in a channel account_id=#{Current.account.id}"
    render json: {
      success: false,
      error: error.message,
      code: 'phone_number_taken',
      phone_number: error.phone_number
    }, status: :unprocessable_entity
  end

  def validate_embedded_signup_params!
    missing_params = []
    missing_params << 'code' if params[:code].blank?
    missing_params << 'waba_id' if Whatsapp::EmbeddedSignupService.waba_id_from(signup_params).blank?

    return if missing_params.empty?

    raise ArgumentError, "Required parameters are missing: #{missing_params.join(', ')}"
  end
end
