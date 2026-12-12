# A ligação recebida da API oficial que alguém atendeu responde ao cliente (#3759). O cartão dela é uma mensagem
# do cliente (Voice::CallMessageBuilder), e por isso marca a conversa como "Esperando há…" (Message#update_waiting_since).
# Atendida, a espera acaba, como numa resposta: pela pessoa no painel, ou pela agente de IA pela porta. A agente não
# encerra a espera enquanto a conversa aguarda uma pessoa (#1377), como acontece com a resposta escrita do robô.
# A ligação perdida mantém a espera: o cliente continua sem resposta.
module Concerns::CallAtendidaNaoEspera
  extend ActiveSupport::Concern

  included do
    after_update_commit :encerrar_a_espera, if: :atendida_agora?
  end

  private

  def atendida_agora?
    whatsapp? && incoming? && saved_change_to_status? && status == 'in_progress' && conversation&.waiting_since.present?
  end

  def encerrar_a_espera
    return if meta.to_h[Waha::Ligacoes::Ia::Atendimento::MARCA].present? && conversation.bot_handoff_waiting?

    conversation.update(waiting_since: nil)
  end
end
