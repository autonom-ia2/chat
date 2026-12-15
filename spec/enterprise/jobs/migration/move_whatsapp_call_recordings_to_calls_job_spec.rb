require 'rails_helper'

# Fork (#3617): a gravação do WhatsApp oficial fica no anexo da mensagem (Concerns::GravacaoDaLigacaoNaMensagem); o job do
# upstream que a move para a ligação não mexe em nada até os leitores de IA do fork lerem `call.recording`.
RSpec.describe Migration::MoveWhatsappCallRecordingsToCallsJob, type: :job do
  let(:account) { create(:account) }
  let(:channel) do
    create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', validate_provider_config: false, sync_templates: false)
  end
  let(:conversation) { create(:conversation, account: account, inbox: channel.inbox) }
  let(:message) { create(:message, conversation: conversation, account: conversation.account, inbox: conversation.inbox, content_type: 'voice_call') }

  def attach_audio(meta = {})
    message.attachments.create!(account: conversation.account, file_type: :audio, meta: meta,
                                file: fixture_file_upload(Rails.root.join('spec/assets/sample.ogg'), 'audio/ogg'))
  end

  it 'leaves the recording and its transcript on the message of a WhatsApp call' do
    call = create(:call, conversation: conversation, provider: :whatsapp, message: message)
    attachment = attach_audio('transcribed_text' => 'hello from whatsapp')

    expect { described_class.perform_now }.not_to have_enqueued_job(Voice::CallTranscriptionJob)

    expect(call.reload.recording).not_to be_attached
    expect(call.transcript).to be_nil
    expect(message.attachments.reload).to contain_exactly(attachment)
    expect(attachment.reload.meta['transcribed_text']).to eq('hello from whatsapp')
  end

  it 'does not queue a transcription for a recording that was never transcribed' do
    create(:call, conversation: conversation, provider: :whatsapp, message: message)
    attach_audio

    expect { described_class.perform_now }.not_to have_enqueued_job(Voice::CallTranscriptionJob)
    expect(message.attachments.reload.count).to eq(1)
  end

  it 'leaves Twilio calls alone' do
    create(:call, conversation: conversation, provider: :twilio, message: message)
    attach_audio

    expect { described_class.perform_now }.not_to(change { message.attachments.count })
  end
end
