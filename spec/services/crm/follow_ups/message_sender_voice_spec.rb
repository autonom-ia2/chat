require 'rails_helper'

# #3298 — o retorno automático em mensagem de voz, no WhatsApp oficial (Cloud).
RSpec.describe Crm::FollowUps::MessageSender do
  let(:account_and_user) { create_account_and_user }
  let(:account) { account_and_user.first }
  let(:user) { account_and_user.last }
  let(:inbox) do
    inbox = create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', validate_provider_config: false,
                                      sync_templates: false).inbox
    inbox.add_members([user.id])
    inbox
  end
  let(:conversation) do
    contact = account.contacts.create!(name: 'Ana', phone_number: '+5511987654321')
    create(:conversation, account: account, inbox: inbox, contact: contact)
  end
  let(:follow_up) do
    create_incoming_message(conversation: conversation)
    pipeline, stage = create_crm_pipeline(account: account, user: user)
    card = account.crm_cards.create!(pipeline: pipeline, stage: stage, inbox: inbox, contact: conversation.contact,
                                     primary_conversation: conversation, title: 'Ana')
    account.crm_follow_ups.create!(card: card, conversation: conversation, title: 'Retomar', due_at: 1.minute.ago,
                                   timezone: 'UTC', automation_mode: :auto_send_message, created_by: user,
                                   metadata: { source: 'ai_followup', message_body: 'Oi, Ana!', delivery_format: 'audio' })
  end

  it 'sends the voice bytes as a voice message, with what was said kept as its transcription' do
    result = described_class.new(follow_up: follow_up, voice: 'opus-bytes').perform

    message = result.message
    expect(message).to have_attributes(content: be_blank, sender: user)
    expect(message.content_attributes).to include('crm_follow_up_id' => follow_up.id, 'crm_follow_up_format' => 'audio')
    attachment = message.attachments.sole
    expect(attachment).to be_audio
    # A transcrição pronta evita a transcrição paga do nosso próprio áudio (Crm::Ai::MediaEnricher).
    expect(attachment.meta).to include('is_voice_message' => true, 'transcribed_text' => 'Oi, Ana!', 'crm_ai_audio_done' => true)
    expect(attachment.file.download).to eq('opus-bytes')
    expect(follow_up.reload.metadata['delivery_format']).to eq('audio')
  end

  it 'marks a text follow-up as text, even when the voice was decided but not made' do
    message = described_class.new(follow_up: follow_up).perform.message

    expect(message.content).to eq('Oi, Ana!')
    expect(message.attachments).to be_empty
    expect(message.content_attributes['crm_follow_up_format']).to eq('texto')
    expect(follow_up.reload.metadata['delivery_format']).to eq('texto')
  end

  it 'never sends the voice once the messaging window has closed' do
    follow_up.conversation.messages.incoming.last.update!(created_at: 30.hours.ago)

    result = described_class.new(follow_up: follow_up, voice: 'opus-bytes').perform

    expect(result.status).not_to eq(:sent)
    expect(conversation.messages.outgoing.joins(:attachments)).to be_empty
  end

  it 'records that a voice touch changed to text at sending time' do
    message = described_class.new(follow_up: follow_up).perform.message

    expect(message.content_attributes['crm_follow_up_format']).to eq('texto')
    expect(follow_up.reload.metadata).to include('delivery_format' => 'texto', 'delivery_format_reason' => 'mudou_no_envio')
  end
end
