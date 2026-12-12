# A ligação recebida da API oficial que alguém atendeu responde ao cliente (#3759). O cartão dela é uma mensagem
# do cliente (Voice::CallMessageBuilder), e por isso marca a conversa como "Esperando há…" (Message#update_waiting_since).
# Atendida, a espera acaba, como numa resposta: quando a pessoa atende no painel, ou quando a ligação termina com conversa
# (LinhaDoTempo.conversou?), que é o que vale para a agente de IA pela porta: ela marca a ligação em curso antes de o áudio
# abrir, e o áudio que não abre termina a ligação como não atendida. A agente não encerra a espera enquanto a conversa
# aguarda uma pessoa (#1377), como a resposta escrita do robô. A ligação perdida mantém a espera.
module Concerns::CallAtendidaNaoEspera
  extend ActiveSupport::Concern

  included do
    after_update_commit :encerrar_a_espera, if: :atendida_agora?
  end

  private

  def atendida_agora?
    return false unless whatsapp? && incoming? && saved_change_to_status? && conversation&.waiting_since.present?

    pessoa_atendeu? || terminou_com_conversa?
  end

  def pessoa_atendeu? = status == 'in_progress' && accepted_by_agent_id.present?

  def terminou_com_conversa? = terminal? && Autonomia::Agents::LinhaDoTempo.conversou?(self)

  def encerrar_a_espera
    return if accepted_by_agent_id.blank? && conversation.bot_handoff_waiting?

    conversation.update(waiting_since: nil)
  end
end
