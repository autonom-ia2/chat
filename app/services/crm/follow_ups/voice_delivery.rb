# #3298 — O retorno automático em mensagem de voz (AutoFollowupRunner). A decisão e a síntese acontecem fora das
# travas do card e do funil, logo depois da composição (a chamada de voz é lenta como a da IA; o DueProcessor segura
# só a linha do toque); o MessageSender só anexa os bytes. Sem os bytes (falha na síntese), o retorno sai em texto e
# o motivo fica gravado no toque.
module Crm::FollowUps::VoiceDelivery
  private

  def prepare_voice(composition)
    @voice_bytes = nil
    @delivery_decision = nil
    return unless voice_candidate?(composition)

    @delivery_decision = decide_delivery(composition)
    @voice_bytes = synthesize_voice(composition['message_body']) if @delivery_decision.audio?
  end

  # Dentro das travas, com a conversa relida, a decisão é refeita: se alguém da equipe assumiu (ou a janela fechou)
  # durante a chamada à IA, o áudio já feito é descartado e o retorno sai em texto, com o motivo novo. Áudio que só
  # passaria a valer agora não é feito aqui (a síntese é lenta demais para rodar dentro das travas).
  def revalidate_voice(composition)
    return if @delivery_decision.blank?

    fresh = decide_delivery(composition)
    return if fresh.audio?

    @delivery_decision = fresh
    @voice_bytes = nil
  end

  def decide_delivery(composition)
    Crm::FollowUps::DeliveryFormat.new(
      follow_up: @follow_up,
      setting: config['format'],
      session_open: messaging_window.can_send_session_message?,
      body: composition['message_body']
    ).decide
  end

  # Só o texto livre que vai mesmo sair: lembrete da equipe, modelo aprovado, não-envio e cliente que respondeu durante a
  # chamada à IA (o toque para ou adia) não viram voz; a síntese é paga.
  def voice_candidate?(composition)
    @send_mode == :free_form && !reminder_mode? && !closure?(composition) && no_send_reason(composition).blank? &&
      new_customer_reply.blank?
  end

  # A mesma credencial que a decisão conferiu (a chave da própria conta), nunca resolvida de novo.
  def synthesize_voice(text)
    agent = @delivery_decision.agent
    Crm::Ai::SpeechClient.new(credential: @delivery_decision.credential).synthesize(
      text,
      voice: Autonomia::Agents::Config.voice_for(agent),
      instructions: Autonomia::Agents::Config.voice_instructions_for(agent)
    )
  rescue StandardError => e
    # O SpeechClient já registra o erro da OpenAI (sem o texto); aqui só o toque que caiu para texto.
    Rails.logger.warn("[crm][follow_up] voice_failed follow_up=#{@follow_up.id} error_type=#{e.class.name}")
    nil
  end

  # O formato e o motivo de cada envio de texto livre: a base da comparação entre texto e áudio.
  def delivery_format_metadata
    return {} if @delivery_decision.blank?
    return { 'delivery_format' => 'texto', 'delivery_format_reason' => 'falha_no_audio' } if voice_failed?

    { 'delivery_format' => @delivery_decision.format, 'delivery_format_reason' => @delivery_decision.reason }
  end

  # O formato do toque anterior não vale para este: cada envio grava o seu (ou nenhum, no modelo e no lembrete).
  def without_delivery_format(metadata)
    metadata.except('delivery_format', 'delivery_format_reason')
  end

  def voice_failed?
    @delivery_decision.audio? && @voice_bytes.blank?
  end

  def voice_for_sender
    @voice_bytes if @delivery_decision&.audio?
  end
end
