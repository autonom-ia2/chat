# Lê na Meta o perfil de quem já tem contato (#4009, Instagram::PerfilDaPessoa). Falha passageira tenta de novo; se não
# passar, fica para a próxima mensagem da pessoa.
class Instagram::PerfilDaPessoaJob < ApplicationJob
  queue_as :default
  retry_on Instagram::CommentsClient::Unavailable, wait: 30.seconds, attempts: 3 do |job, _erro|
    Rails.logger.warn("[InstagramPerfilDaPessoa] sem resposta da Meta contact_inbox=#{job.arguments.first}")
  end

  def perform(contact_inbox_id)
    contact_inbox = ContactInbox.find_by(id: contact_inbox_id)
    Instagram::PerfilDaPessoa.new(contact_inbox).reler! if contact_inbox&.contact
  end
end
