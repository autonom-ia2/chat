# O que o MessageSender manda dentro da janela de conversa: o texto livre e, no retorno automático, a mensagem de voz
# (#3298), cujos bytes chegam prontos do AutoFollowupRunner (VoiceDelivery).
module Crm::FollowUps::SessionSending
  private

  def create_session_message(conversation, sender)
    Messages::MessageBuilder.new(
      sender,
      conversation,
      ActionController::Parameters.new(
        content: metadata['message_body'].to_s.strip,
        private: false,
        content_attributes: session_content_attributes
      )
    ).perform
  end

  def session_content_attributes
    marks = follow_up_marks.merge(format_mark)
    # Só marca o transporte quando o texto realmente depende do Híbrido (a janela oficial pode ter reaberto até o envio).
    return marks unless whatsapp_api_requested? && !whatsapp_window.can_send_session_message?

    # A constante é do MessageSender: no módulo a busca é léxica e não a acharia.
    marks.merge(crm_follow_up_transport: self.class::WHATSAPP_API_TRANSPORT)
  end

  def voice_message?
    @voice.present? && whatsapp_window.can_send_session_message?
  end

  # #3298: mensagem só de voz, com o mesmo remetente do texto. O anexo vai montado antes do save (o envio pelo canal
  # dispara nos callbacks da Message outgoing); `is_voice_message` faz o provedor mandar como mensagem de voz, o mesmo
  # contrato da resposta em voz do agente (Operate::Responder).
  def create_voice_message(conversation, sender)
    message = conversation.messages.new(
      account_id: conversation.account_id, inbox_id: conversation.inbox_id, message_type: :outgoing,
      sender: sender, content: '', private: false,
      content_attributes: follow_up_marks.merge(crm_follow_up_format: 'audio')
    )
    message.attachments.new(account_id: conversation.account_id, file_type: :audio, meta: voice_meta).tap do |att|
      att.file.attach(io: StringIO.new(@voice), filename: 'retorno.ogg', content_type: 'audio/ogg')
    end
    message.save!
    message
  end

  # O texto falado fica como transcrição: o histórico (e o próximo toque) sabe o que foi dito, e a transcrição paga
  # (Crm::Ai::MediaEnricher) não roda sobre o nosso próprio áudio.
  def voice_meta
    { 'is_voice_message' => true, 'transcribed_text' => metadata['message_body'].to_s.strip, 'crm_ai_audio_done' => true }
  end

  # Mensagem de texto de um toque que passou pela decisão de formato (#3298): marca 'texto', para comparar a resposta.
  def format_mark
    metadata['delivery_format'].present? ? { crm_follow_up_format: 'texto' } : {}
  end

  # O formato que de fato saiu (#3298): se a janela fechou até o envio e saiu modelo, o toque não fica marcado como áudio.
  def sent_format_metadata(message)
    return {} if metadata['delivery_format'].blank?

    { 'delivery_format' => message.content_attributes.to_h['crm_follow_up_format'] || 'texto' }
  end
end
