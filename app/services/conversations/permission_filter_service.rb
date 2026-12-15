class Conversations::PermissionFilterService
  attr_reader :conversations, :user, :account

  # for_reading: a lista que só mostra conversas. Com ela, o EE inclui quem só lê (conversation_view); sem ela, o
  # resultado é o que a pessoa pode operar — o padrão, para quem alimenta escrita (ações em massa, encaminhar) (#1800).
  # com_participacao: só a busca passa (#3617). Com "sem responsável" e "participando" juntas, o EE soma a conversa de
  # outra pessoa em que ela participa, que a ConversationPolicy#show? deixa abrir e a busca da main achava. A lista não
  # passa: o painel filtra a lista sem saber quem participa e descartaria essas conversas.
  def initialize(conversations, user, account, plan_hint_selective_filter: false, for_reading: false, com_participacao: false) # rubocop:disable Metrics/ParameterLists
    @conversations = conversations
    @user = user
    @account = account
    @plan_hint_selective_filter = plan_hint_selective_filter
    @for_reading = for_reading
    @com_participacao = com_participacao
  end

  def perform
    return conversations if user_role == 'administrator'

    accessible_conversations
  end

  private

  # A regra de caixa, mais o acesso por funil (#1148): sem acesso configurado, nada muda. As funções personalizadas (EE)
  # partem daqui e herdam o filtro.
  def accessible_conversations
    by_inbox = if @plan_hint_selective_filter
                 hinted_accessible_conversations
               else
                 conversations.where(inbox: user.inboxes.where(account_id: account.id))
               end
    Crm::Access::ConversationScope.new(user: user, account: account, account_user: account_user).apply(by_inbox)
  end

  # Same rows as accessible_conversations. `inbox_id + 0` keeps the planner from
  # driving the query through an inbox scan, which it grossly misestimates when a
  # highly selective filter (e.g. labels) is present on large accounts (CW-7787).
  def hinted_accessible_conversations
    conversations.where(
      '(conversations.inbox_id + 0) IN (
        SELECT inbox_members.inbox_id FROM inbox_members
        INNER JOIN inboxes ON inboxes.id = inbox_members.inbox_id
        WHERE inbox_members.user_id = :user_id AND inboxes.account_id = :account_id
      )',
      user_id: user.id, account_id: account.id
    )
  end

  def account_user
    return @account_user if defined?(@account_user)

    @account_user = AccountUser.find_by(account_id: account.id, user_id: user.id)
  end

  def user_role
    account_user&.role
  end
end

Conversations::PermissionFilterService.prepend_mod_with('Conversations::PermissionFilterService')
