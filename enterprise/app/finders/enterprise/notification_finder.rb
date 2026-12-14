module Enterprise::NotificationFinder
  # conversation_view lê toda conversa das caixas da pessoa (#1800): a notificação continua aberta (#3617).
  READ_ALL_PERMISSIONS = %w[conversation_manage conversation_view].freeze

  private

  def all_conversations_accessible?
    super && account_user&.custom_role_id.blank?
  end

  def accessible_conversations
    return super if account_user&.custom_role_id.blank?

    permissions = account_user.custom_role&.permissions || []
    return super if permissions.intersect?(READ_ALL_PERMISSIONS)

    permitted = custom_role_conversations(permissions)
    permitted ? super.and(permitted) : super.none
  end

  def custom_role_conversations(permissions)
    conversations = @current_account.conversations
    scopes = []
    # Sem atendente inclui o robô que passou a conversa e espera pessoa (#1377), como no filtro da lista.
    scopes << conversations.awaiting_person if permissions.include?('conversation_unassigned_manage')
    scopes << conversations.where(participant_exists) if permissions.include?('conversation_participating_manage')
    scopes.reduce(conversations.where(assignee_id: current_user.id), :or) if scopes.any?
  end

  def participant_exists
    ConversationParticipant.where(user_id: current_user.id)
                           .where(ConversationParticipant.arel_table[:conversation_id].eq(Conversation.arel_table[:id]))
                           .arel.exists
  end
end
