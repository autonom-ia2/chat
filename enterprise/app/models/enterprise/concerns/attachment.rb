module Enterprise::Concerns::Attachment
  extend ActiveSupport::Concern

  included do
    include ConversationMonitors::AttachmentTracking

    after_create_commit :enqueue_audio_transcription, unless: :importado?
    # Broadcast the message update so the FE bubble picks up the new audio
    # attachment immediately. Without this, the FE has to wait until Whisper
    # finishes (or fall back to a page refresh) — and if Whisper returns blank,
    # the bubble never gets the audio at all.
    after_create_commit :broadcast_message_update_for_audio, unless: :importado?
  end

  private

  # Fork (#3326): the audio of an imported past message is neither transcribed nor announced.
  def importado?
    message&.importada?
  end

  # #3508: the recording of a WAHA call is transcribed per channel with the account's own OpenAI key
  # (Waha::Ligacoes::Resumo), never by this path, which would spend the platform's credits on the whole stereo file.
  def gravacao_da_ligacao?
    meta.to_h['gravacao_da_ligacao'] == true
  end

  def enqueue_audio_transcription
    return unless file_type.to_sym == :audio
    return if gravacao_da_ligacao?
    # This callback can run twice for one new attachment. When the incoming message updates its
    # conversation, the conversation autosaves the message and commits the attachment again before
    # ActiveStorage clears its pending upload. Two jobs would both call OpenAI and use two credits.
    return if @audio_transcription_enqueued

    @audio_transcription_enqueued = true
    # No file.attached? guard: the social-media ingest path saves the
    # Attachment before attaching the blob. AudioTranscriptionJob retries
    # on ActiveStorage::FileNotFoundError to ride out that race.
    Messages::AudioTranscriptionJob.perform_later(id)
  end

  def broadcast_message_update_for_audio
    return unless file_type.to_sym == :audio
    return unless message
    # Without an attached file, the message serializer's audio_metadata path
    # dereferences `file.metadata[:width]` on nil and raises. The pre-attach
    # broadcast wouldn't carry useful audio info anyway — skip until upload completes.
    return unless file.attached?

    message.reload.send_update_event
  end
end
