require 'rails_helper'

# #3332 — Captain in a WhatsApp group: it says nothing (no answer, no handoff message) and the conversation opens for the
# team. In a direct chat of the same inbox it keeps answering.
RSpec.describe MessageTemplates::HookExecutionService do
  let(:account) { create(:account, custom_attributes: { plan_name: 'startups' }) }
  let(:inbox) { create(:channel_api, account: account).inbox }
  let(:assistant) { create(:captain_assistant, account: account) }

  before do
    account.enable_features!('captain_integration')
    create(:captain_inbox, captain_assistant: assistant, inbox: inbox)
    allow(Captain::Conversation::ResponseBuilderJob).to receive(:perform_later)
  end

  def customer_writes_in(chat_id)
    contact = create(:contact, account: account, custom_attributes: { 'waha_whatsapp_chat_id' => chat_id })
    contact_inbox = create(:contact_inbox, contact: contact, inbox: inbox, source_id: SecureRandom.uuid)
    conversation = create(:conversation, account: account, inbox: inbox, contact: contact, contact_inbox: contact_inbox, status: :pending)
    conversation.update!(ai_assignee: assistant)
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming)
    conversation.reload
  end

  def exhaust_captain_limit!
    account.update!(limits: { 'captain_responses' => 100 },
                    custom_attributes: account.custom_attributes.merge('captain_responses_usage' => 100))
  end

  it 'does not answer in a group and opens the conversation without an owner' do
    conversation = customer_writes_in('120363000000000000@g.us')

    expect(Captain::Conversation::ResponseBuilderJob).not_to have_received(:perform_later)
    expect(conversation).to be_open
    expect(conversation).to be_awaiting_person
    expect(conversation.messages.outgoing).to be_empty
  end

  it 'does not send the handoff message to a group when the limit is over' do
    exhaust_captain_limit!

    conversation = customer_writes_in('120363000000000000@g.us')

    expect(conversation).to be_open
    expect(conversation.messages.outgoing).to be_empty
  end

  it 'keeps answering in a direct chat' do
    conversation = customer_writes_in('5511999999999@c.us')

    expect(Captain::Conversation::ResponseBuilderJob).to have_received(:perform_later).with(conversation, assistant, kind_of(Integer))
    expect(conversation).to be_pending
    expect(conversation.ai_assignee).to eq(assistant)
  end

  it 'keeps sending the handoff message in a direct chat when the limit is over' do
    exhaust_captain_limit!

    expect(customer_writes_in('5511999999999@c.us').messages.outgoing.count).to eq(1)
  end
end
