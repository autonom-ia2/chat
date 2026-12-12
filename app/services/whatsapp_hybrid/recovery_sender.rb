# O contato de uma mensagem "não suportada" que o WhatsappHybrid::UnsupportedRecovery tenta recuperar (chat#1489): os
# chats dele que se perguntam ao motor e a prova de que o remetente que o motor devolve é ele.
#
# O WhatsApp passou a mandar o remetente 1:1 em `@lid`, e o contato da Cloud não tem o lid (#3751). Vale quando a própria
# sessão da caixa diz que o lid é o telefone do contato (o mesmo `phone_of_lid` da ligação no híbrido, #3748), também na
# forma equivalente do número (o celular brasileiro antigo sem o 9, como a Cloud já trata o contato). O lid
# provado fica guardado no contato, para a próxima não perguntar. Motor sem resposta levanta Waha::Client::Error (quem
# chama tenta de novo); lid que a sessão não conhece (404) não é o contato.
class WhatsappHybrid::RecoverySender
  C_US = '@c.us'.freeze
  S_WHATSAPP = '@s.whatsapp.net'.freeze
  LID = '@lid'.freeze

  def self.normalized(jid)
    value = jid.to_s
    value.end_with?(S_WHATSAPP) ? "#{value.delete_suffix(S_WHATSAPP)}#{C_US}" : value
  end

  def initialize(contact, connection, client)
    @contact = contact
    @connection = connection
    @client = client
    @lid_phones = {}
  end

  # O número do contato em `@c.us` (o caminho do spike), mais o chat id que o motor já guardou nele, se for `@c.us`.
  # Contato só com `@lid`: não há chat para perguntar.
  def chat_ids
    @chat_ids ||= begin
      phone = @contact&.phone_number.to_s.delete('^0-9')
      known = Waha::ContactChatId.values(@contact, :chat_id, :jid).select { |id| phone_chat_id?(id) }
      ([phone.present? ? "#{phone}#{C_US}" : nil] + known).compact.uniq
    end
  end

  def contact?(jid)
    jid = self.class.normalized(jid)
    return true if known_ids.include?(jid)

    jid.end_with?(LID) && lid_of_contact?(jid)
  end

  private

  # `<dígitos>@c.us`: também vai no caminho da URL do motor.
  def phone_chat_id?(chat_id)
    digits = chat_id.delete_suffix(C_US)
    chat_id.end_with?(C_US) && digits.present? && digits.delete('0-9').empty?
  end

  def known_ids
    @known_ids ||= chat_ids + [stored_lid].compact
  end

  def stored_lid
    @contact&.custom_attributes.to_h[Waha::ContactChatId::LID].presence
  end

  def lid_of_contact?(lid)
    @lid_phones[lid] = phone_of_lid(lid) unless @lid_phones.key?(lid)
    return false unless phone_candidates(@lid_phones[lid]).intersect?(chat_ids)

    remember_lid(lid)
    true
  end

  def phone_of_lid(lid)
    # `max_retries: 0`: conexão caída vira Waha::Client::Timeout, que o job trata como passageiro.
    response = @client.phone_of_lid(session: @connection.session_name, lid: lid, max_retries: 0)
    self.class.normalized(response['pn']) if response.is_a?(Hash)
  rescue Waha::Client::NotFound
    nil
  end

  # O telefone do lid e as formas dele que valem como o mesmo contato (Whatsapp::PhoneNumberNormalizationService).
  def phone_candidates(jid)
    return [] unless jid && phone_chat_id?(jid)

    Whatsapp::PhoneNumberNormalizationService.new(@connection.inbox).phone_number_candidates(jid.delete_suffix(C_US))
                                             .map { |number| "#{number}#{C_US}" }
  end

  # Só a chave do lid, sob trava e sobre o contato relido: o chat id de envio da WAHA e os demais atributos ficam. Lid
  # já guardado fica. Falhar ao guardar não impede a recuperação.
  def remember_lid(lid)
    @contact.with_lock do
      attributes = @contact.custom_attributes.to_h
      next if attributes[Waha::ContactChatId::LID].present?

      @contact.update!(custom_attributes: attributes.merge(Waha::ContactChatId::LID => lid))
    end
  rescue ActiveRecord::RecordInvalid => e
    Rails.logger.info("[whatsapp_hybrid] recovery lid not stored contact=#{@contact.id} error=#{e.class}")
  end
end
