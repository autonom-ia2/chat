# A ligação recebida da API oficial que alguém atendeu responde ao cliente (#3759). O cartão dela é uma mensagem
# do cliente (Voice::CallMessageBuilder), e por isso marca a conversa como "Esperando há…" (Message#update_waiting_since).
# Atendida, a espera acaba, como numa resposta: quando a pessoa atende no painel, ou quando a ligação termina com conversa
# (LinhaDoTempo.conversou?), que é o que vale para a agente de IA pela porta: ela marca a ligação em curso antes de o áudio
# abrir, e o áudio que não abre termina a ligação como não atendida. A agente não encerra a espera enquanto a conversa
# aguarda uma pessoa (#1377), como a resposta escrita do robô. A ligação perdida mantém a espera.
#
# O fim não depende da mudança de status: o encerramento (Waha::Ligacoes::Fim) recarrega a ligação ao marcar o resumo,
# e o `saved_change_to_status?` some antes do commit. Vale a ligação encerrada com conversa e a espera que começou antes
# do fim dela: a mensagem do cliente depois da ligação abre uma espera nova, que só a resposta encerra.
module Concerns::CallAtendidaNaoEspera
  extend ActiveSupport::Concern

  included do
    after_update_commit :encerrar_a_espera, if: :atendida_agora?
  end

  private

  def atendida_agora?
    return false unless whatsapp? && incoming? && conversation&.waiting_since.present?

    pessoa_atendeu? || terminou_com_conversa?
  end

  def pessoa_atendeu? = saved_change_to_status? && status == 'in_progress' && accepted_by_agent_id.present?

  def terminou_com_conversa?
    terminal? && Autonomia::Agents::LinhaDoTempo.conversou?(self) && conversation.waiting_since <= Crm::Ai::Ligacoes.fim(self)
  end

  def encerrar_a_espera
    return if accepted_by_agent_id.blank? && conversation.bot_handoff_waiting?

    conversation.update(waiting_since: nil)
  end
end
