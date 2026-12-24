# O telefone de quem escreve nesta conversa, como o WhatsApp o entregou (#4010). Nunca o da ficha: ali cabe um telefone que a pessoa
# disse, porque uma regra da conta grava o que foi dito (Autonomia::Decisores::Aplicador), e quem escrevesse o número da dona
# passaria por ela.
#
# - Oficial e Twilio: a identidade do vínculo desta conversa. Sem telefone, ela é o código da Meta, que não é número. Outro vínculo do
#   mesmo contato não serve: a API de contatos abre um a partir do telefone da ficha.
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

    numero = entregue(conversation, conversation.inbox.channel).to_s
    numero if numero.present? && numero.delete('0-9').empty?
  end

  def entregue(conversation, channel)
    case channel
    when Channel::Whatsapp, Channel::TwilioSms then do_vinculo(conversation.contact_inbox&.source_id.to_s, channel)
    when Channel::Api then do_celular(conversation.contact) if channel.waha_provider?
    end
  end

  # No Twilio, o prefixo diz que é WhatsApp; no SMS, qualquer um escreve pelo número de outro.
  def do_vinculo(source_id, channel)
    return source_id if channel.is_a?(Channel::Whatsapp)

    source_id.delete_prefix(TWILIO) if source_id.start_with?(TWILIO)
  end

  def do_celular(contact)
    Waha::ContactChatId.values(contact, :chat_id, :jid).find { |id| id.end_with?(C_US) }&.delete_suffix(C_US)
  end
end
