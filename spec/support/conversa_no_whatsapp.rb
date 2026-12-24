# #4010: a conversa de quem escreve pelo WhatsApp, com o número onde cada canal o entrega.
module ConversaNoWhatsapp
  # Pelo celular (WAHA). `numero` nil: a pessoa escondeu o telefone, e só o `@lid` chega.
  def conversa_pelo_celular(account, numero, contact: nil, inbox: nil)
    inbox ||= create(:channel_api, account: account, additional_attributes: { 'provider' => 'waha', 'session' => '5511999990000' }).inbox
    contact ||= create(:contact, account: account, phone_number: nil)
    endereco = { 'waha_whatsapp_chat_id' => numero ? "#{numero}@c.us" : '99887766554433@lid', 'waha_whatsapp_jid' => numero && "#{numero}@c.us",
                 'waha_whatsapp_lid' => '99887766554433@lid' }.compact
    contact.update!(custom_attributes: contact.custom_attributes.merge(endereco))
    create(:conversation, account: account, inbox: inbox, contact: contact,
                          contact_inbox: create(:contact_inbox, contact: contact, inbox: inbox, source_id: SecureRandom.uuid))
  end

  # Oficial. source_id: os dígitos, ou o código da Meta para quem escondeu o telefone.
  def conversa_no_oficial(account, source_id, contact: nil)
    inbox = create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false).inbox
    contact ||= create(:contact, account: account, phone_number: nil)
    create(:conversation, account: account, inbox: inbox, contact: contact,
                          contact_inbox: create(:contact_inbox, contact: contact, inbox: inbox, source_id: source_id))
  end
end

RSpec.configure { |config| config.include ConversaNoWhatsapp }
