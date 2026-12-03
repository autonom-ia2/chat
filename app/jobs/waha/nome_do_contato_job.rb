# Troca o nome automático de um contato pelo nome que o WhatsApp informa (#3330). Ver Waha::NomeDoContato.
# Esgotadas as tentativas, nada se perde: o nome continua sendo o telefone, e a próxima mensagem do cliente, passado o
# intervalo, busca de novo.
class Waha::NomeDoContatoJob < ApplicationJob
  queue_as :low

  retry_on Waha::NomeDoContato::SemVaga, wait: 15.seconds, attempts: 20, jitter: 0.5 do |job, _error|
    Rails.logger.info("[waha] nome do contato: sem vaga contact=#{job.arguments.first}")
  end

  retry_on Waha::NomeDoContato::SemResposta, wait: 10.minutes, attempts: 3 do |job, error|
    Rails.logger.warn("[waha] nome do contato: motor sem resposta contact=#{job.arguments.first} #{error.message}")
  end

  def perform(contact_id, inbox_id)
    contact = Contact.find_by(id: contact_id)
    inbox = Inbox.find_by(id: inbox_id)
    return unless contact && inbox && contact.account_id == inbox.account_id

    Waha::NomeDoContato.new(contact: contact, inbox: inbox).perform
  end
end
