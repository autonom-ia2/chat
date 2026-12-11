# Busca a foto de perfil do contato pela sessão da caixa WAHA (#3677). Ver Waha::FotoDoContato.
class Waha::FotoDoContatoJob < ApplicationJob
  queue_as :low

  def perform(contact_id, inbox_id)
    contact = Contact.find_by(id: contact_id)
    inbox = Inbox.find_by(id: inbox_id)
    return unless contact && inbox && contact.account_id == inbox.account_id && inbox.channel.try(:waha_provider?)

    sessao = Waha::FotoDoContato::Sessao.new(session_name: inbox.channel.additional_attributes.to_h['session'].presence,
                                             inbox_id: inbox.id)
    Waha::FotoDoContato.new(contact: contact, connection: sessao, client: ConversaCanal::ClienteDoMotor.para(inbox.channel)).perform
  end
end
