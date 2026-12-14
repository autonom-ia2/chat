# O PDF ANTES DO 1º PEDAÇO, NA ORDEM DO CANAL (#3273, T11 correção 1; o porquê está em `Operate::CartoesAntesDaFala`).
# Só roda com as referências dos cartões `antes` no meta da cadeia (o turno do contratado Justos que gravou um plano com
# PDF); sem elas, nem consulta: a cadeia de todo outro agente segue byte a byte como era.
#
# No pedaço 0, depois das guardas de sempre (`motivo_da_parada`):
#   1. sob o lock da conversa, com as guardas conferidas de novo, o PDF é postado (uma vez só, pelo token). O commit
#      desse lock é o que manda o PDF ao canal (com os 2 s do `Message#send_reply`);
#   2. o texto espera o PDF sair (`CartoesAntesDaFala.saida`): pendente, o pedaço 0 se reagenda em ESPERA (com o
#      "digitando", e a marca do turno e da fala renovadas, como entre dois pedaços), até o TETO contado do PDF; o job
#      reagendado só confere o canal (`POSTADOS`). Falhou ou passou do TETO, o texto sai assim mesmo, com
#      `fala_degradada` (ids e o motivo). Nenhuma espera fixa: quem libera o texto é o sinal do canal.
# A cadeia que para antes de postar o PDF registra o descarte, como os cartões do último pedaço; a que para depois dele,
# não (o PDF já saiu), nem a refeita pelo dono novo (`@turno_segue`: o turno é respondido de novo).
module Autonomia::Agents::Operate::ChunkedDeliveryJob::CartoesAntesDoPedaco
  Antes = ::Autonomia::Agents::Operate::CartoesAntesDaFala

  private

  # -> nil para postar o pedaço agora (todo pedaço que não é o 1º); :esperando_o_pdf para reagendar o 1º; ou o motivo de
  # parar da revalidação sob o lock do PDF (o mesmo `motivo_da_parada`).
  def cartoes_antes(conversation, agent_inbox, reply_to_message_id, index, meta)
    cartoes = index.zero? ? Antes.do_meta(meta) : []
    return if cartoes.empty?

    motivo = postar_cartoes_antes(conversation, agent_inbox, reply_to_message_id, cartoes, meta) unless meta[Antes::POSTADOS]
    motivo || saida_do_pdf(conversation, agent_inbox, reply_to_message_id, cartoes)
  end

  # Sob o lock: as guardas do pedaço 0 de novo (estado fresco) e o PDF. -> nil, ou o motivo de parar.
  def postar_cartoes_antes(conversation, agent_inbox, reply_to_message_id, cartoes, meta)
    motivo = nil
    conversation.with_lock do
      motivo = motivo_da_parada(conversation, agent_inbox, reply_to_message_id, 0, meta)
      if motivo.nil?
        Antes.postar!(conversation: conversation, cartoes: cartoes, agent_id: agent_inbox.agent.id, sender_id: agent_inbox.agent_bot_id,
                      msg: reply_to_message_id)
      end
    end
    motivo
  end

  # -> :esperando_o_pdf, ou nil para o texto sair (o PDF saiu, não foi postado, ou a espera degradou).
  def saida_do_pdf(conversation, agent_inbox, reply_to_message_id, cartoes)
    saida = Antes.saida(conversation, cartoes)
    return :esperando_o_pdf if saida == :esperar
    return if saida == :pode

    ::Autonomia::Agents::Operate::TelemetriaDoTurno.registrar(:fala_degradada, conversation_id: conversation.id, agent: agent_inbox.agent.id,
                                                                               msg: reply_to_message_id, motivo: saida)
    nil
  end

  # O pedaço 0 de novo, em ESPERA, só para conferir o canal. A marca do turno e a da fala ficam com a cadeia, como entre
  # dois pedaços (`schedule_next`).
  def esperar_o_pdf(conversation, agent_inbox, reply_to_message_id, chunks, meta)
    ::Autonomia::Agents::Operate::TypingIndicator.new(conversation: conversation, agent_inbox: agent_inbox).on
    renovar_o_turno(conversation, reply_to_message_id)
    ::Autonomia::Agents::Operate::FalaDaCadeia.renovar(conversation, agent_inbox.agent, reply_to_message_id)
    self.class.set(wait: Antes::ESPERA)
        .perform_later(conversation.id, agent_inbox.id, reply_to_message_id, chunks, 0, meta.merge(Antes::POSTADOS => true))
  end

  # A cadeia parou no pedaço 0: o cartão que não foi postado não sai. O retry do pedaço já postado (`ja_postado`), o fim
  # da cadeia (`sem_pedaco`), o turno refeito pelo dono novo e o PDF que já saiu não descartam.
  def descartar_cartoes_antes(conversation, agent_inbox, reply_to_message_id, meta, motivo)
    return if %i[ja_postado sem_pedaco].include?(motivo) || @turno_segue
    return if Antes.do_meta(meta).all? { |cartao| Antes.postada?(conversation, cartao['token']) }

    ::Autonomia::Agents::Operate::CartoesDoTurno.descartados(conversation_id: conversation.id, agent: agent_inbox.agent.id,
                                                             msg: reply_to_message_id, motivo: motivo)
  end
end
