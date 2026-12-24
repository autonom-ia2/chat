class AdministratorNotifications::ChannelNotificationsMailer < AdministratorNotifications::BaseMailer
  def facebook_disconnect(inbox, to: nil)
    subject = 'Your Facebook page connection has expired'
    send_notification(subject, to: to, action_url: inbox_url(inbox))
  end

  def instagram_disconnect(inbox, to: nil)
    subject = 'Your Instagram connection has expired'
    send_notification(subject, to: to, action_url: inbox_url(inbox))
  end

  def tiktok_disconnect(inbox, to: nil)
    subject = 'Your TikTok connection has expired'
    send_notification(subject, to: to, action_url: inbox_url(inbox))
  end

  def whatsapp_disconnect(inbox, to: nil)
    subject = 'Your Whatsapp connection has expired'
    send_notification(subject, to: to, action_url: inbox_url(inbox))
  end

  def email_disconnect(inbox, to: nil)
    subject = 'Your email inbox has been disconnected. Please update the credentials for SMTP/IMAP'
    send_notification(subject, to: to, action_url: inbox_url(inbox))
  end

  # #3326 — one person per e-mail: how to reconnect depends on who reads it (Waha::Conexoes::QuemReconecta).
  def waha_disconnect(conexao, pessoa)
    quem = Waha::Conexoes::QuemReconecta.new(conexao.inbox)
    caminho = quem.caminho(pessoa, AccountUser.find_by(account_id: conexao.account_id, user_id: pessoa.id))
    textos = Waha::Conexoes::Textos.new(conexao).email(pessoa, caminho, quem.a_quem_pedir)
    send_notification(textos['assunto'], to: pessoa.email, action_url: waha_connection_url(conexao.inbox, caminho), meta: textos)
  end

  private

  def waha_connection_url(inbox, caminho)
    return "#{inbox_url(inbox)}/connection" if caminho == Waha::Conexoes::QuemReconecta::GESTOR

    conta = "#{ENV.fetch('FRONTEND_URL', nil)}/app/accounts/#{inbox.account_id}"
    caminho ? "#{conta}/autonomia/invite-connection/#{inbox.id}" : "#{conta}/inbox/#{inbox.id}"
  end
end
