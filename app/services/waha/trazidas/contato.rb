# De quem é a conversa da mensagem trazida (#3326). A mesma procura do conector ao vivo: pelos nomes do chat guardados no
# contato e pelo telefone, só entre quem já está nesta caixa, e com preferência para quem tem telefone. Sem ninguém, cria.
#
# Quem já está nesta caixa não é alterado: o nome e o telefone de hoje valem mais que os do histórico.
class Waha::Trazidas::Contato
  GUARDAR = 1.hour
  TELEFONE = 8..15

  def initialize(trazida, pacote)
    @trazida = trazida
    @inbox = trazida.inbox
    @pacote = pacote
  end

  def contact_inbox
    guardado || guardar(da_caixa || criar)
  end

  private

  # As mensagens de um chat vêm aos montes.
  def guardado
    id = Rails.cache.read(chave)
    id && @inbox.contact_inboxes.find_by(id: id)
  end

  def guardar(contact_inbox)
    Rails.cache.write(chave, contact_inbox.id, expires_in: GUARDAR)
    contact_inbox
  end

  def chave
    "waha/trazida/#{@trazida.id}/#{@pacote.chat_id}"
  end

  def da_caixa
    @inbox.contact_inboxes.joins(:contact).merge(conhecidos)
          .reorder(Arel.sql("(COALESCE(contacts.phone_number, '') = '')"), 'contacts.id').first
  end

  def conhecidos
    contatos = Contact.where(account_id: @inbox.account_id)
    achados = Waha::ContactChatId::KEYS.map { |atributo| contatos.where('lower(contacts.custom_attributes ->> ?) IN (?)', atributo, chats) }
    achados << contatos.where(identifier: @pacote.chats)
    achados << contatos.where(phone_number: [telefone, telefone.delete('+')]) if telefone
    achados.reduce(:or)
  end

  def chats
    @pacote.chats.map(&:downcase)
  end

  def telefone
    return @telefone if defined?(@telefone)

    digitos = @pacote.contato['phone_number'].to_s.delete('^0-9')
    @telefone = ("+#{digitos}" if TELEFONE.cover?(digitos.length) && !digitos.start_with?('0'))
  end

  def criar
    ContactInboxWithContactBuilder.new(inbox: @inbox, contact_attributes: dados).perform
  end

  def dados
    { name: @pacote.contato['name'].presence || @pacote.chat_id, phone_number: telefone,
      custom_attributes: { Waha::ContactChatId::CHAT_ID => @pacote.chat_id, Waha::ContactChatId::JID => @pacote.contato['jid'],
                           Waha::ContactChatId::LID => @pacote.contato['lid'] }.compact_blank,
      additional_attributes: { Waha::Trazida::CHAVE => @trazida.id } }
  end
end
