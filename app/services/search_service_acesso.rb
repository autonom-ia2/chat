# O que o fork restringe na busca do SearchService, fora da classe do upstream (que já chega no limite de tamanho).
module SearchServiceAcesso
  private

  # A busca é uma lista de leitura: conversation_view acha toda conversa das caixas da pessoa (for_reading, #1800;
  # upstream #15895 respeita a função personalizada; #3617). com_participacao: a conversa de outra pessoa em que ela
  # participa continua achável, como na busca da main.
  def readable_conversations
    Conversations::PermissionFilterService.new(current_account.conversations, current_user, current_account,
                                               for_reading: true, com_participacao: true).perform
  end

  # Acesso por funil (#1148): só restringe quem tem caixa com acesso configurado.
  def funnel_scope
    @funnel_scope ||= Crm::Access::ConversationScope.new(user: current_user, account: current_account)
  end

  def funnel_visible_conversations
    funnel_scope.apply(accessible_conversations)
  end

  def restrict_messages_to_funnel(query)
    return query unless funnel_scope.restricted?

    query.where(conversation_id: funnel_scope.apply(current_account.conversations).select(:id))
  end
end
