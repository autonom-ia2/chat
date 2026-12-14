class Imap::MicrosoftFetchEmailService < Imap::BaseFetchEmailService
  # #3794 — sem o token guardado, a renovação busca um novo (ou a caixa cai com o motivo); nunca devolve nil ao job.
  def fetch_emails
    fetch_mail_for_channel
  end

  private

  def authentication_type
    'XOAUTH2'
  end

  def imap_password
    Microsoft::RefreshOauthTokenService.new(channel: channel).access_token
  end
end
