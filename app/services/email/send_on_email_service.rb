class Email::SendOnEmailService < Base::SendOnChannelService
  include ReferencesHeaderBuilder

  # Código SMTP da senha recusada (RFC 4954); 454 é passageiro.
  SENHA_RECUSADA = '535'.freeze

  private

  def channel_class
    Channel::Email
  end

  def perform_reply
    return unless message.email_notifiable_message?

    # Microsoft: envia via Graph /sendMail (imune ao Security Defaults que bloqueia SMTP AUTH).
    # Demais provedores: caminho SMTP de sempre (intocado).
    if channel.microsoft?
      send_via_microsoft_graph
    else
      send_via_smtp
    end
  rescue Net::SMTPAuthenticationError => e
    senha_de_envio_recusada(e)
  rescue StandardError => e
    falhou(e)
  end

  def falhou(error)
    ChatwootExceptionTracker.new(error, account: message.account).capture_exception
    Messages::StatusUpdateService.new(message, 'failed', error.message).perform
  end

  # #3715 — o servidor de saída que a pessoa informou recusou a senha (535): a caixa avisa (cartão, lista e Guia) e a
  # resposta fica como não enviada, com o passo. O 454 (falha passageira) segue como erro comum. No Google, a recusa é do
  # token, e no envio pela plataforma, nossa: erro comum também.
  def senha_de_envio_recusada(error)
    return falhou(error) unless smtp_da_caixa? && error.message.to_s.start_with?(SENHA_RECUSADA)

    channel.envio_recusado!
    # O job roda no idioma padrão; o passo aparece na conversa no idioma da conta.
    passo = I18n.with_locale(message.account.locale) { I18n.t('errors.inboxes.envio_recusado') }
    Messages::StatusUpdateService.new(message, 'failed', passo).perform
  end

  def smtp_da_caixa?
    channel.provider.blank? && channel.smtp_enabled
  end

  def send_via_microsoft_graph
    result = Microsoft::SendMailService.new(
      channel: channel,
      message: message,
      to_emails: to_emails,
      cc_emails: cc_emails,
      bcc_emails: bcc_emails,
      subject: mail_subject,
      html_body: html_body,
      text_body: text_body,
      in_reply_to: in_reply_to,
      references: references_header
    ).perform

    Rails.logger.info("Email message #{message.id} sent via Microsoft Graph API with source_id: #{result.message_id}")
    message.update(source_id: result.message_id)
  end

  def send_via_smtp
    reply_mail = ConversationReplyMailer.with(account: message.account).email_reply(message).deliver_now
    Rails.logger.info("Email message #{message.id} sent with source_id: #{reply_mail.message_id}")
    message.update(source_id: reply_mail.message_id)
    channel.envio_ok! if smtp_da_caixa?
  end

  def to_emails
    content_attrs = message.content_attributes
    to_list = content_attrs&.dig('to_emails') || content_attrs&.dig(:to_emails)
    to_list.presence || [contact&.email].compact
  end

  def cc_emails
    content_attrs = message.content_attributes
    content_attrs&.dig('cc_emails') || content_attrs&.dig(:cc_emails) || []
  end

  def bcc_emails
    content_attrs = message.content_attributes
    content_attrs&.dig('bcc_emails') || content_attrs&.dig(:bcc_emails) || []
  end

  def mail_subject
    subject = conversation.additional_attributes&.dig('mail_subject')
    return "[##{conversation.display_id}] #{I18n.t('conversations.reply.email_subject')}" if subject.nil?

    conversation.messages.chat.count > 1 ? "Re: #{subject}" : subject
  end

  def html_body
    content_attrs = message.content_attributes
    html_content = content_attrs&.dig('email', 'html_content', 'reply')

    if html_content.present?
      html_content
    elsif message.content.present?
      ChatwootMarkdownRenderer.new(message.outgoing_content).render_message
    else
      ''
    end
  end

  def text_body
    content_attrs = message.content_attributes
    content_attrs&.dig('email', 'text_content', 'reply') || message.content || ''
  end

  def in_reply_to
    incoming_message = conversation.messages.incoming.last
    content_attrs = incoming_message&.content_attributes
    message_id = content_attrs&.dig('email', 'message_id')
    message_id.present? ? "<#{message_id}>" : nil
  end

  # Cadeia completa de References (mesma lógica do SMTP, via ReferencesHeaderBuilder)
  # para preservar o threading em conversas longas; cai no In-Reply-To se não houver cadeia.
  def references_header
    build_references_header(conversation, in_reply_to).presence || in_reply_to
  end
end
