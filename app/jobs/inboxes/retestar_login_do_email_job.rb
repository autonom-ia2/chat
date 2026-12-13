# #3794 — a caixa de senha que o servidor recusou volta sozinha quando o login passa de novo (o servidor estava em
# manutenção, a senha voltou). Só testa o login, sem ler e-mail; quem chama é o Inboxes::FetchImapEmailInboxesJob, a
# cada 15 min por caixa. Salvar o canal com a senha nova também desmarca, na hora (InboxesController#update).
class Inboxes::RetestarLoginDoEmailJob < ApplicationJob
  queue_as :scheduled_jobs

  def perform(channel)
    return unless channel.motivo_da_queda == 'login_recusado'

    imap = EmailConexao::ServidorInformado.imap(channel.imap_address, port: channel.imap_port, ssl: channel.imap_enable_ssl)
    Imap::Authentication.authenticate!(imap, channel.imap_authentication, channel.imap_login, channel.imap_password)
    channel.reauthorized!
  rescue StandardError => e
    Rails.logger.info "[IMAP::FETCH_EMAIL_SERVICE] Login still refused for inbox #{channel.inbox.id} : #{e.class}"
  ensure
    desconectar(imap)
  end

  private

  def desconectar(imap)
    imap.disconnect if imap && !imap.disconnected?
  rescue StandardError
    nil
  end
end
