# Fork (#3617): a gravação da ligação do WhatsApp oficial continua como anexo de áudio da mensagem da ligação, como antes
# do 4.20.3, que passou a guardá-la na própria ligação (`call.recording`). É do anexo que a IA do funil
# (Crm::Ai::LeitorDeMidia), o Copiloto e a Automação leem o que foi dito; a bolha da ligação toca dos dois lugares.
# Sai quando esses leitores lerem `call.recording` (#3629). Ligação sem mensagem segue o
# caminho do upstream.
module Concerns::GravacaoDaLigacaoNaMensagem
  def upload_recording
    return super if @call.message.blank?

    # A bolha recebe a gravação na hora pelo callback do anexo de áudio (Enterprise::Concerns::Attachment).
    @upload_status = @call.message.with_lock { anexar_gravacao_na_mensagem }
  end

  private

  def anexar_gravacao_na_mensagem
    return 'already_uploaded' if @call.recording.attached? || @call.message.attachments.exists?(file_type: :audio)

    @call.message.attachments.create!(account_id: @call.account_id, file_type: :audio, file: params[:recording])
    'uploaded'
  end
end
