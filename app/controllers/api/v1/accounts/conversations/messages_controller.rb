class Api::V1::Accounts::Conversations::MessagesController < Api::V1::Accounts::Conversations::BaseController
  include Crm::IdempotentRequests

  before_action :ensure_api_inbox, only: :update

  def index
    @messages = message_finder.perform
  end

  def create
    return create_mcp_message if mcp_integration_token_request?

    @message = Messages::MessageBuilder.new(Current.user || @resource, @conversation, params).perform
  rescue StandardError => e
    if mcp_integration_token_request?
      # A response may already be rendered when capture/commit fails. Replace it
      # through the response setters rather than attempting a second render.
      self.status = :unprocessable_entity
      self.content_type = 'application/json'
      self.response_body = { error: sanitized_error_message(e.message) }.to_json
    else
      render_could_not_create_error(e.message)
    end
  end

  def update
    Messages::StatusUpdateService.new(message, permitted_params[:status], permitted_params[:external_error]).perform
    @message = message
  end

  def destroy
    ActiveRecord::Base.transaction do
      # keeps the forward marker so replies to a deleted forward stay out of this conversation
      message.update!(content: I18n.t('conversations.messages.deleted'), content_type: :text,
                      content_attributes: message.content_attributes.slice('forwarded_message_id').merge(deleted: true))
      message.attachments.destroy_all
    end
  end

  def retry
    return if message.blank?

    ::SendReplyJob.perform_later(message.id) if claim_message_retry
  rescue StandardError => e
    render_could_not_create_error(e.message)
  end

  def translate
    return head :ok if already_translated_content_available?

    translated_content = translate_message

    if translated_content.present?
      translations = {}
      translations[permitted_params[:target_language]] = translated_content
      translations = message.translations.merge!(translations) if message.translations.present?
      message.update!(translations: translations, translation_provider: translation_provider)
    end

    render json: { content: translated_content }
  rescue Integrations::GoogleTranslate::Client::InvalidCredentials => e
    render_could_not_create_error(e.message)
  rescue Google::Cloud::Error => e
    # `details` carries the clean human message; `message` includes gRPC debug noise
    render_could_not_create_error(e.details.presence || e.message)
  end

  private

  def create_mcp_message
    key = request.headers[Crm::IdempotentRequests::IDEMPOTENCY_HEADER].to_s
    unless key.match?(/\A[a-zA-Z0-9_-]{8,100}\z/)
      return render json: {
        error: { code: 'agents.idempotency.required', message: 'A valid Idempotency-Key header is required.' }
      }, status: :unprocessable_entity
    end

    # The claim, message and replayable response commit together. A failed render
    # or response write rolls everything back, before after_create_commit sends.
    IdempotencyKey.transaction(requires_new: true) do
      with_idempotency do
        message_params = params.permit(:content, :private).merge(message_type: 'outgoing')
        @message = Messages::MessageBuilder.new(Current.user, @conversation, message_params).perform
        render :create
      end
    end
  end

  def idempotency_namespace
    return super unless mcp_integration_token_request?

    "mcp:#{current_integration_token.id}"
  end

  def translation_provider
    'google_translate'
  end

  def translate_message
    hook = Current.account.hooks.find_by(app_id: 'google_translate')
    Integrations::GoogleTranslate::ProcessorService.new(hook: hook).translate_message(message, permitted_params[:target_language]) if hook
  end

  def message
    @message ||= @conversation.messages.find(permitted_params[:id])
  end

  def message_finder
    @message_finder ||= MessageFinder.new(@conversation, params)
  end

  def claim_message_retry
    message.with_lock do
      next false unless message.failed?

      Messages::StatusUpdateService.new(message, 'sent').perform
      previous_source_id = message.source_id
      retry_attributes = { content_attributes: retry_content_attributes }
      retry_attributes[:source_id] = nil unless @conversation.inbox.api? || @conversation.inbox.web_widget?
      message.update!(retry_attributes)
      if retry_attributes.key?(:source_id) && previous_source_id.present?
        Rails.logger.info "Cleared older source ID #{previous_source_id} for message #{message.id}"
      end
      true
    end
  end

  # #3989: o reenvio fica marcado: a confirmação dada antes dele não vale pelo que só chegou depois (SimDoCliente).
  def retry_content_attributes
    kept_content_attributes.merge('reenviada_em' => Time.current.to_i)
  end

  def kept_content_attributes
    return message.content_attributes if message.content_attributes.dig('whatsapp_contact_info', 'type') == 'request'
    # #3715: no e-mail, os destinatários (to/cc/bcc), o assunto e o encaminhamento ficam. Sem eles, a resposta reenviada
    # iria ao contato da conversa, e um encaminhamento ao destinatário errado. Só o erro sai.
    return message.content_attributes.except('external_error') if @conversation.inbox.email?

    {}
  end

  def permitted_params
    params.permit(:id, :target_language, :status, :external_error)
  end

  def already_translated_content_available?
    message.translations.present? && message.translations[permitted_params[:target_language]].present?
  end

  # API inbox check
  def ensure_api_inbox
    # Only API inboxes can update messages
    render json: { error: 'Message status update is only allowed for API inboxes' }, status: :forbidden unless @conversation.inbox.api?
  end
end

Api::V1::Accounts::Conversations::MessagesController.prepend_mod_with('Api::V1::Accounts::Conversations::MessagesController')
