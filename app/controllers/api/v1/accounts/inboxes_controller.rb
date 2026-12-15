class Api::V1::Accounts::InboxesController < Api::V1::Accounts::BaseController
  include Api::V1::InboxesHelper
  before_action :fetch_inbox, except: [:index, :create]
  before_action :fetch_agent_bot, only: [:set_agent_bot]
  # we are already handling the authorization in fetch inbox
  before_action :check_authorization, except: [:show, :update]
  before_action -> { authorize(Inbox, :update_connection?) }, only: [:update]

  include Api::V1::Accounts::Concerns::InboxHealthManagement
  include Api::V1::Accounts::Concerns::InboxSecretManagement
  include Api::V1::Accounts::Concerns::InboxCredentialGuard
  before_action :check_connector_link, only: [:create, :update]
  before_action :check_credential_change, only: [:update]
  include Api::V1::Accounts::Concerns::BandwidthConfiguration
  before_action :prepare_bandwidth_configuration, only: [:create, :update]

  def index
    @inboxes = inbox_scope
               .includes(:channel, :portal, :working_hours, :waha_conexao_aberta, { avatar_attachment: :blob })
               .order_by_name
  end

  def show; end

  # Deprecated: This API will be removed in 2.7.0
  def assignable_agents
    @assignable_agents = @inbox.assignable_agents
  end

  def campaigns
    @campaigns = @inbox.campaigns
  end

  def avatar
    @inbox.avatar.attachment.destroy! if @inbox.avatar.attached?
    head :ok
  end

  def create
    # #3793 (PR 5): o e-mail que já chega com a entrada e a saída (a tela nova pede só a senha) é conferido antes de
    # existir, como na edição. Sem isto, a caixa nasceria com a senha errada e não receberia nada, em silêncio.
    return if email_conferido_com_falha?

    ActiveRecord::Base.transaction do
      channel = create_channel
      @inbox = Current.account.inboxes.build(
        {
          name: inbox_name(channel),
          channel: channel
        }.merge(
          permitted_params.except(:channel)
        )
      )
      @inbox.save!
    end
  rescue ActiveRecord::RecordInvalid => e
    raise unless email_ja_conectado?(e)

    # #3793 (PR 5): o e-mail já é a caixa de outra conta da plataforma; a tela nova explica e leva à ajuda da equipe.
    render json: { message: e.record.errors.full_messages.join(', '), codigo: 'email_ja_conectado' }, status: :unprocessable_entity
  end

  def update
    continue_update = false

    ActiveRecord::Base.transaction do
      continue_update = update_branded_email_layout
      raise ActiveRecord::Rollback unless continue_update

      inbox_params = permitted_params.except(:channel, :csat_config)
      inbox_params[:csat_config] = format_csat_config(permitted_params[:csat_config]) if permitted_params[:csat_config].present?
      @inbox.update!(inbox_params)
      update_channel if channel_update_required?
      update_inbox_working_hours
    end

    return unless continue_update
  end

  def agent_bot
    @agent_bot = @inbox.agent_bot
  end

  def set_agent_bot
    if @agent_bot
      agent_bot_inbox = @inbox.agent_bot_inbox || AgentBotInbox.new(inbox: @inbox)
      agent_bot_inbox.agent_bot = @agent_bot
      agent_bot_inbox.save!
    elsif @inbox.agent_bot_inbox.present?
      @inbox.agent_bot_inbox.destroy!
    end
    head :ok
  end

  def enable_whatsapp_api_campaigns
    return head :not_found unless WhatsappApiCampaigns::Config.enabled?
    return head :not_found unless @inbox.api?

    @inbox.channel.enable_whatsapp_api_campaigns!
    @inbox.reload
    render :show
  end

  def disable_whatsapp_api_campaigns
    return head :not_found unless WhatsappApiCampaigns::Config.enabled?
    return head :not_found unless @inbox.api?
    return render json: { error: 'whatsapp_api_campaigns.inbox_has_active_campaigns' }, status: :unprocessable_entity if whatsapp_api_campaigns_active_for_inbox?

    @inbox.channel.disable_whatsapp_api_campaigns!
    @inbox.reload
    render :show
  end

  def destroy
    ::DeleteObjectJob.perform_later(@inbox, Current.user, request.ip) if @inbox.present?
    render status: :ok, json: { message: I18n.t('messages.inbox_deletetion_response') }
  end

  private

  # inbox_view (#452) lists every account inbox for the settings pages. The Inbox policy scope stays
  # membership-based: it also decides which mailboxes feed the CRM calendar. Upgrade 4.19.1: keeps the upstream name
  # (inbox_scope), which the Enterprise controller extends with super.
  def inbox_scope
    return Current.account.inboxes if Current.account_user&.permission_granted?('inbox_view')

    policy_scope(Current.account.inboxes)
  end

  def fetch_inbox
    @inbox = Current.account.inboxes.find(params[:id])
    authorize @inbox, :settings?
  end

  def fetch_agent_bot
    @agent_bot = AgentBot.accessible_to(Current.account).find(params[:agent_bot]) if params[:agent_bot]
  end

  def whatsapp_api_campaigns_active_for_inbox?
    Current.account.whatsapp_api_campaigns.where(inbox: @inbox, status: %i[scheduled running paused]).exists?
  end

  def create_channel
    return unless allowed_channel_types.include?(permitted_params[:channel][:type])

    account_channels_method.create!(permitted_params(channel_type_from_params::EDITABLE_ATTRS)[:channel].except(:type))
  end

  def allowed_channel_types
    %w[web_widget api email line telegram whatsapp sms]
  end

  def update_inbox_working_hours
    @inbox.update_working_hours(params.permit(working_hours: Inbox::OFFISABLE_ATTRS)[:working_hours]) if params[:working_hours]
  end

  def update_channel
    channel_attributes = get_channel_attributes(@inbox.channel_type)
    return if permitted_params(channel_attributes)[:channel].blank?

    validate_and_update_email_channel(channel_attributes) if @inbox.inbox_type == 'Email'
    # A mail server that failed the check is not saved (#2027).
    raise ActiveRecord::Rollback if performed?

    reauthorize_and_update_channel(channel_attributes)
    update_channel_feature_flags
  end

  def channel_update_required?
    permitted_params(get_channel_attributes(@inbox.channel_type))[:channel].present?
  end

  def email_conferido_com_falha?
    channel = permitted_params(Channel::Email::EDITABLE_ATTRS)[:channel]
    return false unless channel&.dig(:type) == 'email'

    # Sem o teste de conexão (IMAP desligado), o servidor informado passa pela validação do mesmo jeito.
    channel[:imap_enabled] ? validate_email_channel(Channel::Email::EDITABLE_ATTRS, channel) : conferir_servidores_informados(channel)
    false
  rescue StandardError => e
    render json: { message: e.message, codigo: e.try(:codigo) || 'entrada_falhou' }, status: :unprocessable_entity
    true
  end

  def email_ja_conectado?(error)
    error.record.is_a?(Channel::Email) && error.record.errors.of_kind?(:email, :taken)
  end

  def validate_and_update_email_channel(channel_attributes)
    validate_email_channel(channel_attributes, channel_params_with_stored_secrets)
  rescue StandardError => e
    render json: { message: e.message, codigo: e.try(:codigo) }.compact, status: :unprocessable_entity and return
  end

  def reauthorize_and_update_channel(_channel_attributes)
    # A blank password or token keeps the stored one: it only goes back to administrators (#2027).
    @inbox.channel.update!(channel_update_params)
    @inbox.channel.reauthorized! if @inbox.channel.respond_to?(:reauthorized!)
  end

  def update_channel_feature_flags
    return unless @inbox.web_widget?
    return unless permitted_params(Channel::WebWidget::EDITABLE_ATTRS)[:channel].key? :selected_feature_flags

    @inbox.channel.selected_feature_flags = permitted_params(Channel::WebWidget::EDITABLE_ATTRS)[:channel][:selected_feature_flags]
    @inbox.channel.save!
  end

  def format_csat_config(config)
    formatted = {
      'display_type' => config['display_type'] || 'emoji',
      'message' => config['message'] || '',
      :survey_rules => {
        'operator' => config.dig('survey_rules', 'operator') || 'contains',
        'values' => config.dig('survey_rules', 'values') || []
      },
      'button_text' => config['button_text'] || 'Please rate us',
      'language' => config['language'] || 'en',
      'response_window_days' => config.fetch('response_window_days', @inbox.csat_response_window_days)
    }
    formatted.merge({ 'template' => config['template'].presence }.compact)
  end

  def update_branded_email_layout
    return true unless params.key?(:branded_email_layout)

    branded_email_layout = normalized_branded_email_layout

    unless Current.account.feature_enabled?(:branded_email_templates)
      return true if branded_email_layout.blank?

      render_could_not_create_error('Branded email templates feature is not enabled')
      return false
    end

    unless @inbox.email?
      return true if branded_email_layout.blank?

      render_could_not_create_error('Branded email layout is only supported for email inboxes')
      return false
    end

    @inbox.update_branded_email_layout!(branded_email_layout)
    true
  rescue ActiveRecord::RecordInvalid => e
    render_could_not_create_error(e.record.errors.full_messages.join(', '))
    false
  end

  def normalized_branded_email_layout = params[:branded_email_layout] == 'null' ? nil : params[:branded_email_layout]

  def inbox_attributes
    [:name, :avatar, :greeting_enabled, :greeting_message, :enable_email_collect, :csat_survey_enabled,
     :enable_auto_assignment, :working_hours_enabled, :out_of_office_message, :timezone, :allow_messages_after_resolved,
     :lock_to_single_conversation, :portal_id, :sender_name_type, :business_name,
     { csat_config: [:display_type, :message, :button_text, :language, :response_window_days,
                     { survey_rules: [:operator, { values: [] }],
                       template: [:name, :template_id, :friendly_name, :content_sid, :approval_sid, :created_at, :language, :status] }] }]
  end

  def permitted_params(channel_attributes = [])
    # We will remove this line after fixing https://linear.app/chatwoot/issue/CW-1567/null-value-passed-as-null-string-to-backend
    params.each { |k, v| params[k] = params[k] == 'null' ? nil : v }
    params.permit(*inbox_attributes, channel: [:type, *channel_attributes])
  end

  def channel_type_from_params
    {
      'web_widget' => Channel::WebWidget,
      'api' => Channel::Api,
      'email' => Channel::Email,
      'line' => Channel::Line,
      'telegram' => Channel::Telegram,
      'whatsapp' => Channel::Whatsapp,
      'sms' => Channel::Sms
    }[permitted_params[:channel][:type]]
  end

  def get_channel_attributes(channel_type)
    channel_type.constantize.const_defined?(:EDITABLE_ATTRS) ? channel_type.constantize::EDITABLE_ATTRS.presence : []
  end
end

Api::V1::Accounts::InboxesController.prepend_mod_with('Api::V1::Accounts::InboxesController')
