# A agente de voz chama a equipe (#3530): o cliente pediu uma pessoa (ferramenta chamar_alguem_da_equipe) ou a OpenAI
# caiu no meio da ligação. O mesmo caminho do agente de texto (Operate::Responder#handoff_if_signaled): com a flag
# `agente_so_informa` (#2154), a agente só registra o aviso e a IA de Atribuição decide quem recebe; sem ela, a conversa
# passa para a equipe com o `bot_handoff!`. Devolve se alguém da equipe ficou sabendo: a agente só diz "a equipe foi
# avisada" quando é verdade. Quando nenhum dos dois caminhos chega a uma pessoa (a Atribuição não vai avaliar, ou a
# conversa não é desta agente e ninguém está nela), a reserva: o pedido de pessoa aos administradores.
module Autonomia::Agents::Voz::AvisoAEquipe
  # O que o cliente pediu, nas palavras que a agente entendeu, vira nota privada logo depois do aviso (#3530): quem abrir
  # a conversa sabe para quê foi chamado, sem esperar o resumo da gravação. O cliente não recebe a nota. Depois, como a
  # NotaDoEncaminhamento: a nota da agente não entra na decisão de passar nem na avaliação da Atribuição; entra só na
  # memória da conversa (LinhaDoTempo, #3606), como contexto.
  NOTA = 'Na ligação, o cliente pediu para falar com uma pessoa: %<motivo>s'.freeze
  MARCA_DA_NOTA = 'autonomia_voz_pedido_de_pessoa'.freeze

  module_function

  def avisar!(agent:, conversation:, reason:, motivo: nil)
    avisar_e_anotar(agent: agent, conversation: conversation, reason: reason, motivo: motivo).first
  end

  # [avisou, anotou]: se a equipe foi avisada e se a nota DESTE pedido entrou na conversa (sem aviso, a agente só diz
  # que o pedido "ficou registrado" quando a nota dele existe). `nota`: o texto pronto da nota, no lugar do pedido de
  # pessoa (o turno de depois da ligação, #3606: "Combinado na ligação: …", ou o cliente que ficou sem resposta).
  def avisar_e_anotar(agent:, conversation:, reason:, motivo: nil, nota: nil)
    avisou = avisar_quem_cuida(agent, conversation, reason)
    [avisou, anotar(agent, conversation, nota.presence || pedido_de_pessoa(motivo)).present?]
  end

  def pedido_de_pessoa(motivo)
    motivo = motivo.to_s.squish
    format(NOTA, motivo: motivo) if motivo.present?
  end

  def avisar_quem_cuida(agent, conversation, reason)
    if Autonomia::Agents::AgenteSoInforma.ligada?(conversation.account)
      Autonomia::Agents::AgenteSoInforma.fala_comecou!(agent: agent, conversation: conversation, reason: reason, message: nil)
      desfecho = Autonomia::Agents::AgenteSoInforma.fala_terminou!(conversation)
      # Sem funil, sem passagem, guarda do Evaluator ou falha ao agendar: no texto a conversa fica com o agente até
      # alguém pegar (decisão de 24/10); na voz o cliente ouviria "avisei a equipe" sem ninguém saber.
      return true if Crm::Ai::AvaliacaoDepoisDaFala::VAI_AVALIAR.include?(desfecho)

      avisar_administradores(conversation)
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

    case passar_sob_trava(conversation, agent_inbox)
    when true then true
    # Sem passar porque uma pessoa já está na conversa, ou já à espera de uma: a equipe já está com o cliente. Sem
    # passar porque a conversa não é desta agente (aberta, sem ninguém, sem o espelho dela): ninguém sabe ainda.
    when false then pessoa_na_conversa?(conversation) || avisar_administradores(conversation)
    else avisar_administradores(conversation)
    end
  end

  # true: passou; false: a conversa não estava com esta agente; nil: o banco falhou (no log e no rastreador). A reserva
  # fica fora daqui, para não rodar duas vezes quando ela mesma falha.
  def passar_sob_trava(conversation, agent_inbox)
    passou = conversation.reload.with_lock do
      next false unless Autonomia::Agents::Operate.espelho_no_comando?(conversation, agent_inbox)

      conversation.bot_handoff!
      true
    end
    Autonomia::Agents::NotaDoEncaminhamento.postar(conversation) if passou
    passou
  rescue ActiveRecord::ActiveRecordError => e
    Rails.logger.error("[voz] passar a conversa falhou conv=#{conversation.id} #{e.class}: #{e.message.truncate(200)}")
    ChatwootExceptionTracker.new(e, account: conversation.account).capture_exception
    nil
  end

  def pessoa_na_conversa?(conversation)
    conversation.assignee_id.present? || conversation.bot_handoff_waiting?
  end

  # Nunca levanta: a nota não pode impedir o aviso à equipe.
  def anotar(agent, conversation, texto)
    return if texto.blank?

    agent_inbox = Autonomia::Agents::AgentInbox.kept.find_by(agent: agent, inbox_id: conversation.inbox_id)
    Messages::MessageBuilder.new(
      nil, conversation,
      ActionController::Parameters.new(content: texto, message_type: 'outgoing', private: true,
                                       sender_type: 'AgentBot', sender_id: agent_inbox&.agent_bot_id,
                                       content_attributes: { MARCA_DA_NOTA => true })
    ).perform
  rescue StandardError => e
    Rails.logger.warn("[voz] nota do pedido de pessoa falhou conv=#{conversation.id} #{e.class}")
    nil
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
