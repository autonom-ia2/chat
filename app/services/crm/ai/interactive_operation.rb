# Somente as operações interativas migradas: autorização na execução e na leitura do resultado.
# Uma operação por tipo de IA interativa; acima do limite de linhas desde o funil não salvo (#1384).
class Crm::Ai::InteractiveOperation # rubocop:disable Metrics/ClassLength
  attr_reader :context

  def initialize(data)
    @data = data
    @inputs = data.fetch('inputs').deep_symbolize_keys
    @account = Account.find(data.fetch('account_id'))
    @account_user = @account.account_users.find(data.fetch('account_user_id'))
    @user = @account_user.user
    @context = { account: @account, account_user: @account_user, user: @user }
  end

  def authorize! # rubocop:disable Metrics/CyclomaticComplexity, Metrics/MethodLength
    authorize_requester!
    case @data.fetch('operation')
    when 'meeting_times', 'meeting_invite', 'meeting_summary' then authorize_meeting!
    when 'card_summary', 'card_evaluate' then authorize_card!
    when 'copilot_run', 'copilot_chat' then authorize_copilot!
    when 'copilot_text' then authorize_copilot_text!
    when 'agent_test', 'agent_suggest' then authorize_agent!
    when 'agent_base_compare' then authorize_agent_base!
    when 'email_rewrite' then authorize_email!
    when 'stage_criteria', 'stage_criteria_draft', 'pipeline_when_to_use' then authorize_pipeline!
    when 'stage_criteria_xray' then authorize_saved_pipeline!
    when 'meta_funnel_stages' then authorize_meta_funnel!
    when 'meta_ads_daily_action' then authorize_meta_ads_panel!
    when 'meta_ads_quote_message' then authorize_meta_ads_quote!
    when 'whatsapp_template_suggestion' then authorize_whatsapp_templates!
    when Crm::MetaAds::ComentariosIa::EnsaioNaFila::OPERACAO then Crm::MetaAds::ComentariosIa::EnsaioNaFila.autorizar!(@context, @inputs)
    when Crm::MetaAds::ComentariosIa::Venda::ExemploNaFila::OPERACAO
      Crm::MetaAds::ComentariosIa::Venda::ExemploNaFila.autorizar!(@context, @inputs)
    when Onboarding::Montagem::NaFila::OPERACAO then Onboarding::Montagem::NaFila.autorizar!(@context)
    else raise ArgumentError, 'unknown_interactive_operation'
    end
  end

  def perform # rubocop:disable Metrics/CyclomaticComplexity, Metrics/AbcSize, Metrics/MethodLength
    case @data.fetch('operation')
    when 'meeting_times', 'meeting_invite', 'meeting_summary' then meeting_result
    when 'card_summary' then card_summary
    when 'card_evaluate'
      result = Crm::Ai::Evaluator.new(card: card, trigger: 'manual').perform
      { payload: { status: result.status, suggestion: suggestion_payload(result.suggestion) } }
    when 'copilot_run', 'copilot_chat' then copilot_result
    when 'copilot_text' then Autonomia::Copilot::ConversationCopilot.new(account: @account, **@inputs).perform.to_h
    when 'agent_test', 'agent_suggest' then playground_result
    when 'agent_base_compare' then agent_base_compare
    when 'email_rewrite' then EmailCampaigns::Ai::Rewriter.new(account: @account, **@inputs).perform
    when 'stage_criteria', 'stage_criteria_draft' then stage_criteria_result
    when 'stage_criteria_xray' then Crm::Ai::RaioXDasFrases.new(pipeline: pipeline, stages: @inputs.fetch(:stages), cards: cards_visiveis).perform
    when 'pipeline_when_to_use' then when_to_use_result
    when 'meta_funnel_stages' then Crm::MetaAds::StageTypeSuggester.new(pipeline: meta_funnel, language: @inputs.fetch(:language)).perform
    when 'meta_ads_daily_action' then meta_ads_daily_action
    when 'meta_ads_quote_message' then meta_ads_quote_message
    when 'whatsapp_template_suggestion' then whatsapp_template_suggestion
    when Crm::MetaAds::ComentariosIa::EnsaioNaFila::OPERACAO then Crm::MetaAds::ComentariosIa::EnsaioNaFila.executar(@context, @inputs)
    when Crm::MetaAds::ComentariosIa::Venda::ExemploNaFila::OPERACAO
      Crm::MetaAds::ComentariosIa::Venda::ExemploNaFila.executar(@context, @inputs)
    when Onboarding::Montagem::NaFila::OPERACAO then Onboarding::Montagem::NaFila.executar(@context, @inputs)
    end
  end

  private

  def authorize_requester!
    raise Pundit::NotAuthorizedError unless @account.active?
    return unless @data['integration_token_id']

    token = Crm::IntegrationToken.find(@data['integration_token_id'])
    raise Pundit::NotAuthorizedError if token.revoked? || token.account_user_id != @account_user.id || @account_user.custom_role.blank?
  end

  def authorize_meeting!
    raise Pundit::NotAuthorizedError unless Crm::Config.enabled? && Crm::Config.calendar_meetings_enabled?(@account)

    Pundit.authorize(@context, card, :update?)
  end

  def authorize_card!
    raise Pundit::NotAuthorizedError unless Crm::Config.enabled? && Crm::Ai::Config.enabled?

    Pundit.authorize(@context, card, @data['operation'] == 'card_summary' ? :summarize? : :evaluate_ai?)
    authorize_conversation!(card.primary_conversation) if @data['operation'] == 'card_summary' && card.primary_conversation
  end

  def authorize_copilot!
    authorize_copilot_text!
    authorize_conversation!(conversation)
  end

  # #1872: o texto do e-mail novo, sem conversa — o mesmo gate do copiloto; a conta já foi conferida.
  def authorize_copilot_text!
    enabled = Crm::Config.enabled? && Autonomia::Agents::Config.enabled?(@account) &&
              ActiveModel::Type::Boolean.new.cast(ENV.fetch('CRM_COPILOT_ENABLED', false))
    raise Pundit::NotAuthorizedError unless enabled
  end

  # #1384: sem pipeline_id é o funil ainda não salvo — só nome e conta, nada gravado.
  def pipeline
    scope = @account.crm_pipelines
    @pipeline ||= @inputs[:pipeline_id] ? scope.find(@inputs[:pipeline_id]) : scope.new(name: @inputs[:pipeline_name])
  end

  def authorize_pipeline!
    raise Pundit::NotAuthorizedError unless Crm::Config.enabled? && Crm::Ai::Config.enabled?

    Pundit.authorize(@context, pipeline, :create?) if pipeline.new_record?
    Pundit.authorize(@context, pipeline, :manage_ai?)
  end

  # Funil salvo tem evidência (#1920): os cards que quem pediu pode ver; o rascunho não tem card.
  def stage_criteria_result
    evidencia = pipeline.persisted? ? { cards: cards_visiveis } : {}
    Crm::Ai::StageCriteriaImprover.new(pipeline: pipeline, **evidencia, **@inputs.except(:pipeline_id, :pipeline_name)).perform
  end

  def when_to_use_result
    Crm::Ai::WhenToUseImprover.new(pipeline: pipeline, cards: cards_visiveis, **@inputs.slice(:language, :funil)).perform
  end

  # #1920: a evidência e o raio-x leem conversas de cards; só dos que quem pediu pode ver no CRM.
  def cards_visiveis = Crm::CardPolicy::Scope.new(@context, Crm::Card).resolve

  # O raio-x (#1920) roda nos cards do funil: só funil salvo.
  def authorize_saved_pipeline!
    authorize_pipeline!
    raise Pundit::NotAuthorizedError if pipeline.new_record?
  end

  # Anúncios da Meta (#1047): administrador ou `meta_ads_manage` (#2070, policy Crm::MetaAdsConnection :update?), e só
  # funil ligado ao WhatsApp oficial da conta.
  def authorize_meta_funnel!
    raise Pundit::NotAuthorizedError unless Crm::Config.enabled? && Crm::Ai::Config.enabled?

    Pundit.authorize(@context, ::Crm::MetaAdsConnection, :update?)
    meta_funnel
  end

  def meta_funnel
    connection = ::Crm::MetaAdsConnection.find_by(account_id: @account.id)
    @meta_funnel ||= Crm::MetaAds::Funnels.new(@account, connection).find!(@inputs.fetch(:pipeline_id))
  rescue Crm::MetaAds::Funnels::Error
    raise ActiveRecord::RecordNotFound
  end

  # Anúncios da Meta, F4a (#1100): o mesmo administrador do painel, com a conta de anúncios escolhida.
  def authorize_meta_ads_panel!
    raise Pundit::NotAuthorizedError unless Crm::Config.enabled? && Crm::Ai::Config.enabled?

    Pundit.authorize(@context, ::Crm::MetaAdsConnection, :show?)
    meta_ads_connection
  end

  # A proposta precisa estar entre as paradas, recalculadas agora; nunca se confia no card_id da tela.
  def authorize_meta_ads_quote!
    authorize_meta_ads_panel!
    raise ActiveRecord::RecordNotFound if meta_ads_stalled_card.blank?

    authorize_conversation!(meta_ads_conversation)
  end

  def meta_ads_connection
    @meta_ads_connection ||= ::Crm::MetaAdsConnection.where.not(ad_account_id: nil).find_by!(account_id: @account.id)
  end

  def meta_ads_stalled_card
    @meta_ads_stalled_card ||= Crm::MetaAds::QuoteMessageSuggester.stalled_card(meta_ads_connection, card.id)
  end

  def meta_ads_conversation
    @meta_ads_conversation ||= @account.conversations.find(meta_ads_stalled_card.conversation_id)
  end

  # O consultor (F5, #1110): o run precisa ser da conta (nunca se confia no run_id da tela). Escreve o run (a
  # Analysis reivindica e reserva o teto; se outra operação reivindicou antes, não escreve) e devolve o estado dele.
  def meta_ads_daily_action
    run = ::Crm::MetaAdvisorRun.find_by!(id: @inputs.fetch(:run_id), account_id: @account.id)
    Crm::MetaAds::Advisor::Analysis.write!(run)
    viewer = Crm::MetaAds::VisibleConversations.new(account: @account, account_user: @account_user)
    advice = Crm::MetaAds::Advisor::Analysis.serialize(run.reload, @inputs.fetch(:language), visible: viewer)
    { daily_action: viewer.advice(advice) }
  end

  def meta_ads_quote_message
    suggester = Crm::MetaAds::QuoteMessageSuggester.new(card: card, conversation: meta_ads_conversation, language: @inputs.fetch(:language))
    { quote_message: suggester.perform }
  end

  def whatsapp_template_suggestion
    Whatsapp::Templates::Sugestao.executar(account: @account, inputs: @inputs)
  end

  # Modelos do WhatsApp (#1333): a mesma porta do POST (as duas flags da conta e whatsapp_templates_manage).
  def authorize_whatsapp_templates!
    raise Pundit::NotAuthorizedError unless Whatsapp::Templates::Sugestao.liberada?(@account)

    Pundit.authorize(@context, WhatsappTemplateProfile, :create?, policy_class: WhatsappTemplatePolicy)
  end

  def authorize_email!
    raise Pundit::NotAuthorizedError unless EmailCampaigns::Config.enabled? && Crm::Ai::Config.enabled?

    Pundit.authorize(@context, EmailCampaign, :create?)
  end

  def authorize_agent!
    raise Pundit::NotAuthorizedError unless Autonomia::Agents::Config.enabled?(@account) && @account_user.permission_granted?('autonomia_view')

    agent
  end

  # #1429 (F3): o antes e depois da base de seguros é a porta do "atualizar": Fase 2, autonomia_manage e agente com linha.
  def authorize_agent_base!
    permitido = Autonomia::Agents::Config.enabled?(@account) && Autonomia::Agents::Fase2.ligada?(@account) &&
                @account_user.permission_granted?('autonomia_manage')
    raise Pundit::NotAuthorizedError unless permitido && Autonomia::Agents::BaseDeSeguros.elegivel?(agent)
  end

  # Quem pediu fica guardado como quem viu o antes e depois (só essa pessoa pode atualizar depois).
  def agent_base_compare
    Autonomia::Agents::BaseDeSeguros::Comparacao.new(agent, idioma: I18n.locale.to_s, account_user: @account_user).rodar
  end

  def copilot_result
    service = @data['operation'] == 'copilot_run' ? Autonomia::Copilot::ConversationCopilot : Autonomia::Copilot::ConversationChat
    service.new(conversation: conversation, **@inputs.except(:conversation_id)).perform.to_h
  end

  def meeting_result
    case @data.fetch('operation')
    when 'meeting_times'
      suggestions = Crm::Ai::SuggestMeetingTimeService.new(
        card: card, inbox: @account.inboxes.find(@inputs.fetch(:inbox_id)), agent: @user,
        **@inputs.slice(:date, :duration_minutes, :timezone)
      ).perform
      { suggestions: suggestions, ai_available: Crm::Ai::Config.enabled? && Crm::Ai::CredentialResolver.new(account: @account).configured? }
    when 'meeting_invite'
      Crm::Ai::DraftInviteService.new(card: card, title: @inputs[:title]).perform
    when 'meeting_summary'
      Crm::Ai::MeetingSummaryService.new(meeting: meeting).perform
    end
  end

  def card_summary
    result = Crm::Ai::ConversationSummarizer.new(card: card, force: true).perform
    { payload: { status: result.status, error: result.error,
                 ai_summary: result.text.present? ? { text: result.text, generated_at: result.generated_at } : nil } }
  end

  def meeting
    @meeting ||= @account.crm_meetings.find(@inputs.fetch(:meeting_id))
  end

  def card
    @card ||= @data['operation'] == 'meeting_summary' ? meeting.card : @account.crm_cards.find(@inputs.fetch(:card_id))
  end

  def conversation
    @conversation ||= @account.conversations.find(@inputs.fetch(:conversation_id))
  end

  def authorize_conversation!(record)
    Pundit.authorize(@context, record, :show?)
    Crm::Conversations::AccessAuthorizer.new(**@context).authorize!(record)
  end

  def agent
    @agent ||= Autonomia::Agents::Agent.kept.where(account: @account).where("config->>'system_key' IS NULL").find(@inputs.fetch(:agent_id))
  end

  def playground_result
    test = @data['operation'] == 'agent_test'
    args = @inputs.except(:agent_id)
    result = if test
               Autonomia::Agents::Playground.new(agent: agent, account_user: @account_user, **args).run
             else
               Autonomia::Agents::Copilot.new(agent: agent, **args).suggest
             end
    JSON.parse(ApplicationController.render(
                 template: "api/v1/accounts/autonomia/agents/playground/#{test ? 'test' : 'suggest'}",
                 assigns: { agent: agent, result: result }, formats: [:json]
               ))
  end

  def suggestion_payload(suggestion)
    return if suggestion.blank? || suggestion.fechar_desligado?

    { id: suggestion.id, from_stage_id: suggestion.from_stage_id, to_stage_id: suggestion.to_stage_id,
      to_stage_name: suggestion.to_stage&.name, confidence: suggestion.confidence.to_f,
      reasoning: suggestion.reasoning, status: suggestion.status, created_at: suggestion.created_at }
      .merge(suggestion.fechar ? { fechar: suggestion.fechar } : {})
  end
end
