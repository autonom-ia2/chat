# A agente de voz chama a equipe (#3530): o cliente pediu uma pessoa (ferramenta chamar_alguem_da_equipe) ou a OpenAI
# caiu no meio da ligação. O mesmo caminho do agente de texto (Operate::Responder#handoff_if_signaled): com a flag
# `agente_so_informa` (#2154), a agente só registra o aviso e a IA de Atribuição decide quem recebe; sem ela, a conversa
# passa para a equipe com o `bot_handoff!`. Assim "a equipe foi avisada" é verdade nas duas contas.
module Autonomia::Agents::Voz::AvisoAEquipe
  module_function

  def avisar!(agent:, conversation:, reason:)
    if Autonomia::Agents::AgenteSoInforma.ligada?(conversation.account)
      Autonomia::Agents::AgenteSoInforma.fala_comecou!(agent: agent, conversation: conversation, reason: reason, message: nil)
      Autonomia::Agents::AgenteSoInforma.fala_terminou!(conversation)
    else
      passar!(agent, conversation)
    end
  end

  # Só passa quando o espelho desta agente ainda comanda a conversa (como no texto): com uma pessoa já nela, ou já à
  # espera de uma, a equipe já está com o cliente.
  def passar!(agent, conversation)
    agent_inbox = Autonomia::Agents::AgentInbox.kept.find_by(agent: agent, inbox_id: conversation.inbox_id)
    return if agent_inbox.nil?

    passou = conversation.with_lock do
      next false unless Autonomia::Agents::Operate.espelho_no_comando?(conversation, agent_inbox)

      conversation.bot_handoff!
      true
    end
    Autonomia::Agents::NotaDoEncaminhamento.postar(conversation) if passou
  rescue StandardError => e
    Rails.logger.warn("[voz] passar a conversa falhou conv=#{conversation.id} #{e.class}")
    nil
  end
end
