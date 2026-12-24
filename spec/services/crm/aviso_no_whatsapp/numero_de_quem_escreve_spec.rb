require 'rails_helper'

# #4010: o número de quem escreve vem do WhatsApp, nunca da ficha.
RSpec.describe Crm::AvisoNoWhatsapp::NumeroDeQuemEscreve do
  let(:account) { create(:account) }
  let(:com_telefone) { create(:contact, account: account, phone_number: '+5511911112222') }

  it 'no celular, é o endereço que o conector gravou, também quando a mensagem veio pelo @lid', :aggregate_failures do
    conversation = conversa_pelo_celular(account, '551187654321', contact: com_telefone)
    expect(described_class.de(conversation)).to eq('551187654321')

    com_telefone.update!(custom_attributes: com_telefone.custom_attributes.merge('waha_whatsapp_chat_id' => '99887766554433@lid'))
    expect(described_class.de(conversation.reload)).to eq('551187654321')
  end

  it 'no oficial e no Twilio, é a identidade do vínculo desta conversa', :aggregate_failures do
    expect(described_class.de(conversa_no_oficial(account, '5511987654321', contact: com_telefone))).to eq('5511987654321')

    twilio = create(:channel_twilio_sms, :whatsapp, account: account).inbox
    vinculo = create(:contact_inbox, contact: com_telefone, inbox: twilio, source_id: 'whatsapp:+5511987654321')
    conversation = create(:conversation, account: account, inbox: twilio, contact: com_telefone, contact_inbox: vinculo)
    expect(described_class.de(conversation)).to eq('5511987654321')
  end

  it 'número oculto não tem número, mesmo com telefone na ficha', :aggregate_failures do
    expect(described_class.de(conversa_pelo_celular(account, nil, contact: com_telefone))).to be_nil
    expect(described_class.de(conversa_no_oficial(account, 'BR.1234567890', contact: com_telefone))).to be_nil
  end

  # A primeira mensagem veio com o número oculto, e a conversa ficou nesse vínculo.
  it 'no oficial, vale o telefone que a Meta entregou depois, e não o vínculo que a equipe abriu pela ficha', :aggregate_failures do
    conversation = conversa_no_oficial(account, 'BR.1234567890', contact: com_telefone)
    da_ficha = ContactInboxBuilder.new(contact: com_telefone, inbox: conversation.inbox).perform
    create(:conversation, account: account, inbox: conversation.inbox, contact: com_telefone, contact_inbox: da_ficha)
    expect(described_class.de(conversation.reload)).to be_nil

    Whatsapp::IdentifierSyncService.new(contact_inbox: conversation.contact_inbox, contact: com_telefone).perform(source_ids: %w[5511987654321])
    expect(described_class.de(conversation.reload)).to eq('5511987654321')
  end

  it 'no site, no SMS e sem conversa, ninguém tem número', :aggregate_failures do
    sms = create(:channel_twilio_sms, account: account).inbox
    vinculo = create(:contact_inbox, contact: com_telefone, inbox: sms, source_id: '+5511987654321')

    expect(described_class.de(create(:conversation, account: account, contact: com_telefone))).to be_nil
    expect(described_class.de(create(:conversation, account: account, inbox: sms, contact: com_telefone, contact_inbox: vinculo))).to be_nil
    expect(described_class.de(nil)).to be_nil
  end
end
