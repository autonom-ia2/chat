# #3332 — em grupo do WhatsApp o agente da plataforma fica sempre calado (Operate.vinculo_que_atenderia). Uma conversa no
# nome de quem nunca vai falar sumiria de "Não atribuídas" e do rodízio, sem ninguém saber. Então o grupo é da equipe:
#
# - ele não nasce no nome do espelho do agente (Conversation#set_active_bot_conversation), nem volta a ele quando a pessoa
#   sai da conversa (Conversations::AssignmentService);
# - o que já está no nome do espelho é solto na próxima mensagem do grupo (ReplyJob), sem aviso, nota nem entrega: fica sem
#   dono, como numa caixa sem agente;
# - a Atribuição do CRM não o entrega a um agente de IA (Crm::Entrega::ParaIa.alvo): a regra cai para alguém da equipe.
#
# Só o espelho de um vínculo nosso nesta caixa. Robô externo, que segue recebendo as mensagens do grupo, não muda.
module Autonomia::Agents::Operate::GrupoComAEquipe
  module_function

  # O robô `robo` é um agente nosso, e a conversa é de grupo: ele não vai responder.
  def robo_calado?(conversation, robo)
    robo.is_a?(AgentBot) && ::Crm::WhatsappGroupDetector.group_conversation?(conversation) &&
      ::Autonomia::Agents::AgentInbox.kept.exists?(account_id: conversation.account_id, inbox_id: conversation.inbox_id,
                                                   agent_bot_id: robo.id)
  end

  # -> true quando soltou. Com a conversa travada e relida: quem assumiu antes fica com ela, e a que já espera pessoa
  # (bot_handoff!) já aparece para a equipe.
  def soltar(conversation)
    return false unless robo_calado?(conversation, conversation.ai_assignee)

    solta = false
    travada = ::Conversation.find(conversation.id)
    travada.with_lock do
      next if travada.assignee_id.present? || travada.bot_handoff_waiting? || !robo_calado?(travada, travada.ai_assignee)

      travada.update!(ai_assignee: nil, status: travada.pending? ? :open : travada.status)
      solta = true
    end
    solta
  end
end
