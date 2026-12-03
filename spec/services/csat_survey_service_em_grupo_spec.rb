require 'rails_helper'

# #3332 — a pesquisa de satisfação não sai em conversa de grupo do WhatsApp, e continua saindo na conversa individual da
# mesma caixa.
RSpec.describe CsatSurveyService do
  let(:account) { create(:account) }
  let(:inbox) { create(:channel_api, account: account).inbox.tap { |caixa| caixa.update!(csat_survey_enabled: true) } }

  def pesquisas_ao_resolver(chat_id)
    contact = create(:contact, account: account, custom_attributes: { 'waha_whatsapp_chat_id' => chat_id })
    contact_inbox = create(:contact_inbox, contact: contact, inbox: inbox, source_id: SecureRandom.uuid)
    conversation = create(:conversation, account: account, inbox: inbox, contact: contact, contact_inbox: contact_inbox, status: :resolved)
    described_class.new(conversation: conversation).perform
    conversation.messages.where(content_type: :input_csat).count
  end

  it 'não sai no grupo' do
    expect(pesquisas_ao_resolver('120363000000000000@g.us')).to eq(0)
  end

  it 'sai na conversa individual' do
    expect(pesquisas_ao_resolver('5511999999999@c.us')).to eq(1)
  end
end
