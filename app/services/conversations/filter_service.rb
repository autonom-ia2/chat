class Conversations::FilterService < FilterService
  ATTRIBUTE_MODEL = 'conversation_attribute'.freeze

  def initialize(params, user, account)
    @account = account
    super(params, user)
  end

  def perform
    # Anúncio de origem (#2271): para quem não vê o anúncio, o filtro por campanha sai sem os ids de anúncio.
    # Quem lê vem do Current: com token de API, o `current_user` que o controller passa vem vazio.
    @params[:payload] = Crm::AnuncioDeOrigem::FiltroDeConversas.payload(
      @params[:payload], user: Current.user, account_user: Current.account_user, account: @account
    )
    validate_query_operator
    @conversations = query_builder(@filters['conversations'])
    mine_count, unassigned_count, all_count, = set_count_for_all_conversations
    assigned_count = all_count - unassigned_count

    {
      conversations: conversations,
      count: {
        mine_count: mine_count,
        assigned_count: assigned_count,
        unassigned_count: unassigned_count,
        all_count: all_count
      }
    }
  end

  def base_relation
    # :messages is deliberately not preloaded: the list payload fetches messages through
    # scoped queries (last message, last_non_activity_message), which bypass the preload.
    conversations = @account.conversations.includes(
      :taggings, { assignee: { avatar_attachment: [:blob] } }, { contact: { avatar_attachment: [:blob] } }, :team,
      :contact_inbox
    ).preload(
      inbox: :channel,
      ai_assignee: { avatar_attachment: [:blob] }
    )

    Conversations::PermissionFilterService.new(
      conversations,
      @user,
      @account,
      plan_hint_selective_filter: label_filter_present?,
      for_reading: true
    ).perform
  end

  def current_page
    @params[:page] || 1
  end

  def filter_config
    {
      entity: 'Conversation',
      table_name: 'conversations'
    }
  end

  # #3151: "Criada em" e "Última atividade" contam o dia no fuso da conta.
  def fuso_dos_filtros_de_data
    @fuso_dos_filtros_de_data ||= Filters::DateFilterHelper.fuso_da_conta(@account)
  end

  def conversations
    fixadas = ConversaFixada.no_topo(@params[:fixadas_primeiro], @user, @account)
    Conversations::SortService.apply(@conversations, @params[:sort_by], fixadas: fixadas).page(current_page)
  end

  private

  # The planner hint only pays off when the label condition positively narrows the
  # result set: `equal_to` joined by AND. Negative/presence operators or an OR in the
  # payload leave the result broad, where the inbox index is the better driver.
  def label_filter_present?
    payload = @params[:payload].to_a
    return false if payload.any? { |query_hash| query_hash[:query_operator].to_s.casecmp('or').zero? }

    payload.any? { |query_hash| query_hash[:attribute_key] == 'labels' && query_hash[:filter_operator] == 'equal_to' }
  end
end
