# A agente de voz chama a equipe (#3530): o cliente pediu uma pessoa (ferramenta chamar_alguem_da_equipe) ou a OpenAI
# caiu no meio da ligação. O mesmo caminho do agente de texto (Operate::Responder#handoff_if_signaled): com a flag
# `agente_so_informa` (#2154), a agente só registra o aviso e a IA de Atribuição decide quem recebe; sem ela, a conversa
# passa para a equipe com o `bot_handoff!`. Devolve se alguém da equipe ficou sabendo: a agente só diz "a equipe foi
# avisada" quando é verdade.
module Autonomia::Agents::Voz::AvisoAEquipe
  module_function

  def avisar!(agent:, conversation:, reason:)
    if Autonomia::Agents::AgenteSoInforma.ligada?(conversation.account)
      Autonomia::Agents::AgenteSoInforma.fala_comecou!(agent: agent, conversation: conversation, reason: reason, message: nil)
      Autonomia::Agents::AgenteSoInforma.fala_terminou!(conversation)
      true
    else
      passar!(agent, conversation)
    end
  end

  # Só passa quando o espelho desta agente ainda comanda a conversa (como no texto): com uma pessoa já nela, ou já à
  # espera de uma, a equipe já está com o cliente. A trava é tomada no registro relido: a conversa que chega pode estar
  # suja (display_id gravado pelo gatilho, mudança de outro caminho), e o with_lock recusa registro com mudança não
  # salva. Se o banco falhar mesmo assim, o erro aparece no log e no rastreador e os administradores recebem o pedido
  # de pessoa: o cliente pediu uma pessoa e alguém precisa saber.
  def passar!(agent, conversation)
    agent_inbox = Autonomia::Agents::AgentInbox.kept.find_by(agent: agent, inbox_id: conversation.inbox_id)
    return avisar_administradores(conversation) if agent_inbox.nil?

    passou = conversation.reload.with_lock do
      next false unless Autonomia::Agents::Operate.espelho_no_comando?(conversation, agent_inbox)

      conversation.bot_handoff!
      true
    end
    Autonomia::Agents::NotaDoEncaminhamento.postar(conversation) if passou
    # Sem passar: uma pessoa já está na conversa, ou já à espera de uma. A equipe já está com o cliente.
    true
  rescue ActiveRecord::ActiveRecordError => e
    Rails.logger.error("[voz] passar a conversa falhou conv=#{conversation.id} #{e.class}: #{e.message.truncate(200)}")
    ChatwootExceptionTracker.new(e, account: conversation.account).capture_exception
    avisar_administradores(conversation)
  end

  # A reserva: a mesma notificação de pedido de pessoa que o CRM manda quando ninguém pôde ser chamado
  # (Crm::Entrega::AvisoSemNinguem), aos administradores da caixa ou, sem nenhum nela, aos da conta. Devolve se ao menos
  # uma saiu (o NotificationBuilder não cria para contato bloqueado nem para quem não vê a conversa).
  def avisar_administradores(conversation)
    admins = AccountUser.where(account_id: conversation.account_id).administrator.select(:user_id)
    destino = conversation.inbox.members.where(id: admins).presence || User.where(id: admins)
    destino.map do |admin|
      NotificationBuilder.new(notification_type: 'conversation_handoff_request', user: admin, account: conversation.account,
                              primary_actor: conversation, secondary_actor: nil).perform
    end.any?
  end
end
