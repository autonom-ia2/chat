# O LADO DO RESPONDER COM PARA QUEM A RESPOSTA SOBRE O SEGURO FOI ESCRITA (#4147, `Operate::DestinoDoSeguro`). Incluído no
# `Operate::Responder`.
module Autonomia::Agents::Operate::ComDestinoDoSeguro
  Destino = ::Autonomia::Agents::Operate::DestinoDoSeguro

  private

  # Antes de ler a conversa. O agente já mostrou seguro a esta ficha, e a resposta pode sair do que está escrito, sem consulta nova: vale
  # para onde a conversa entrega agora. No turno que consulta pela primeira vez, quem guarda é a consulta.
  def guardar_o_destino
    vinculos = ContactInbox.where(contact_id: @conversation.contact_id).select(:id)
    delivery.seguro_para! if ::Carteira::Confirmacao.where(contact_inbox_id: vinculos).where.not(consultada_em: nil).exists?
  end

  # A última guarda da hora de postar, com a conversa travada e relida. -> o Result de quem não posta, ou nil. O motivo vai no `error`:
  # no turno de evento, é o job dele que tenta de novo ou chama a equipe.
  def silencio_por_destino_mudado
    return unless Destino.mudou?(@conversation, @delivery&.destino_do_seguro)

    @destino_mudou = true
    registrar_silencio(Destino::MOTIVO)
    self.class::Result.new(status: :silenced, error: Destino::MOTIVO)
  end

  # Fora da trava: o turno é refeito com uma consulta nova, ou a equipe assume.
  def seguir_com_o_destino_novo
    return unless @destino_mudou

    @turno_segue = true if Destino.seguir(@conversation, @agent_inbox, mensagem_id: @reply_to_message_id, posse: @posse)
  end
end
