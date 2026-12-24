# O telefone de quem escreve nesta conversa, como o WhatsApp o entregou (#4010). Nunca o da ficha: ali cabe um telefone que a pessoa
# disse, porque uma regra da conta grava o que foi dito (Autonomia::Decisores::Aplicador), e quem escrevesse o número da dona
# passaria por ela.
#
# - Oficial e Twilio: a identidade do vínculo desta conversa. Quem escreveu a primeira vez com o número oculto fica no vínculo do código
#   da Meta, e o telefone que ela entrega depois vira outro vínculo do mesmo contato, sem conversa (Whatsapp::IdentifierSyncService). O
#   vínculo com conversa pode ter nascido da ficha, quando a equipe escreveu primeiro, e não conta.
# - Celular (WAHA): o vínculo é um código sorteado, e o endereço fica no contato (Waha::ContactChatId). Vale o que termina em `@c.us`,
#   que é o número. O `@lid` é de quem escondeu o telefone.
#
# nil para número oculto e para qualquer outro canal: é um cliente, nunca a equipe.
module Crm::AvisoNoWhatsapp::NumeroDeQuemEscreve
  C_US = '@c.us'.freeze
  TWILIO = 'whatsapp:+'.freeze

  module_function

  # -> só os dígitos, ou nil.
  def de(conversation)
    return if conversation&.inbox.nil?

    entregues(conversation, conversation.inbox.channel).find { |numero| numero.present? && numero.delete('0-9').empty? }
  end

  def entregues(conversation, channel)
    case channel
    when Channel::Whatsapp then dos_vinculos(conversation)
    # O prefixo diz que é WhatsApp: no SMS, qualquer um escreve pelo número de outro.
    when Channel::TwilioSms then dos_vinculos(conversation).filter_map { |id| id.delete_prefix(TWILIO) if id.start_with?(TWILIO) }
    when Channel::Api then channel.waha_provider? ? [do_celular(conversation.contact)] : []
    else []
    end
  end

  def dos_vinculos(conversation)
    sem_conversa = ContactInbox.where(contact_id: conversation.contact_id, inbox_id: conversation.inbox_id).where.missing(:conversations)
    [conversation.contact_inbox&.source_id, *sem_conversa.order(:id).pluck(:source_id)].compact
  end

  def do_celular(contact)
    Waha::ContactChatId.values(contact, :chat_id, :jid).find { |id| id.end_with?(C_US) }&.delete_suffix(C_US)
  end
end
