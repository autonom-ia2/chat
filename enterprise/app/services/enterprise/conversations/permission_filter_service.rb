module Enterprise::Conversations::PermissionFilterService
  def perform
    return filter_by_permissions(permissions) if user_has_custom_role?

    super
  end

  private

  def user_has_custom_role?
    user_role == 'agent' && account_user&.custom_role_id.present?
  end

  def permissions
    account_user&.permissions || []
  end

  def filter_by_permissions(permissions)
    # Permission-based filtering with hierarchy
    # conversation_manage > conversation_unassigned_manage > conversation_participating_manage
    # conversation_view lê tudo o que alcança, mas só nas listas de leitura (for_reading, #1800).
    if permissions.include?('conversation_manage') || reads_all?(permissions)
      accessible_conversations
    elsif permissions.include?('conversation_unassigned_manage')
      filter_unassigned_and_mine(participating: @com_participacao && permissions.include?('conversation_participating_manage'))
    elsif permissions.include?('conversation_participating_manage')
      filter_participating_and_mine
    else
      Conversation.none
    end
  end

  def reads_all?(permissions)
    @for_reading && permissions.include?('conversation_view')
  end

  def filter_participating_and_mine
    conversations = accessible_conversations

    conversations
      .where(assignee_id: user.id)
      .or(conversations.where(id: participant_conversation_ids))
  end

  # Fork (#3617): com as duas chaves e com_participacao (só a busca), soma a conversa em que a pessoa participa, como a
  # ConversationPolicy#show? já deixa abrir. A lista fica como na main.
  def filter_unassigned_and_mine(participating: false)
    conversations = accessible_conversations
    scope = conversations.awaiting_person.or(conversations.assigned_to(user))
    participating ? scope.or(conversations.where(id: participant_conversation_ids)) : scope
  end

  def participant_conversation_ids
    ConversationParticipant.where(account_id: account.id, user_id: user.id).select(:conversation_id)
  end
end
