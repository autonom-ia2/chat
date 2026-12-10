class Api::V1::Accounts::Contacts::ConversationsController < Api::V1::Accounts::Contacts::BaseController
  RESULTS_PER_PAGE = 25

  # Scoped to a conversation, this returns it with the ones created around it: the in-thread
  # navigation walks the whole history and never needs more than that.
  def index
    # Fork (#1849): a ficha do contato ordena pela criação. O resumo das mensagens vem em lote (upstream #16825).
    conversations = if params[:conversation_id].present?
                      conversation_with_neighbours(params[:conversation_id])
                    else
                      permitted_conversations.order(created_at: :desc, id: :desc).limit(RESULTS_PER_PAGE)
                    end
    @conversations = Conversations::MessageSummaryLoader.new(conversations).perform
  end

  private

  # Só leitura (#1849): quem lê a caixa sem atender também vê as conversas anteriores. A regra mora em
  # Contacts::ConversasLegiveis, a mesma da ficha de Relacionamentos (#2895).
  def permitted_conversations
    ::Contacts::ConversasLegiveis.call(@contact.id, user: Current.user, account: Current.account).includes(
      :assignee, :contact, :taggings, :contact_inbox
    ).preload(
      inbox: :channel,
      ai_assignee: { avatar_attachment: [:blob] }
    )
  end

  def conversation_with_neighbours(display_id)
    conversation = permitted_conversations.find_by!(display_id: display_id)

    [neighbour(conversation, :older), conversation, neighbour(conversation, :newer)].compact
  end

  def neighbour(conversation, direction)
    comparison = direction == :older ? '<' : '>'
    order = direction == :older ? :desc : :asc

    permitted_conversations
      .where("(conversations.created_at, conversations.id) #{comparison} (?, ?)", conversation.created_at, conversation.id)
      .order(created_at: order, id: order)
      .first
  end
end
