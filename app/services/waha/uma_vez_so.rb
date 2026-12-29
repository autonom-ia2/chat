# Por cima do Messages::MessageBuilder do Chatwoot (#4259): a mensagem do WhatsApp entra no painel uma vez só. O conector manda em
# `source_id` o id dela (#4262) e, quando fica sem resposta, manda de novo. A segunda recebe a que já existe, sem criar outra nem
# avisar ninguém.
module Waha::UmaVezSo
  # Vale até o fim da transação, para aquele id naquela caixa: a entrega ao vivo, a repetida e a do histórico (Trazidas::Gravar)
  # esperam uma pela outra, e as outras mensagens não esperam.
  def self.travar!(inbox_id, id)
    chave = "waha/mensagem/#{inbox_id}/#{id}"
    Message.connection.execute(Message.sanitize_sql_array(['SELECT pg_advisory_xact_lock(hashtextextended(?, 0))', chave]))
  end

  # O arquivo só sobe depois que a mensagem foi gravada. Se essa subida falhou, o conector repete a mensagem, e falta só ele.
  def self.completar(mensagem, arquivos)
    mensagem.attachments.reorder(:id).zip(Array(arquivos)) do |anexo, arquivo|
      blob = anexo.file.blob
      next if blob.nil? || !arquivo.respond_to?(:tempfile) || blob.service.exist?(blob.key)

      blob.upload_without_unfurling(arquivo.tempfile)
    end
  end

  def perform
    id = @params[:source_id].to_s
    return super if id.blank? || !do_conector?

    existente = nil
    Message.transaction do
      Waha::UmaVezSo.travar!(@conversation.inbox_id, id)
      existente = a_que_ja_existe(id)
      super if existente.nil?
    end
    return @message if existente.nil?

    Waha::UmaVezSo.completar(existente, @attachments)
    @message = existente
  end

  private

  # Do mesmo contato: a mensagem de lista de transmissão chega a cada pessoa com o mesmo id.
  # A que entrou só com o aviso de que o arquivo faltou não responde pela que traz o arquivo.
  def a_que_ja_existe(id)
    do_contato = Message.unscoped.joins(:conversation).where(conversations: { contact_id: @conversation.contact_id })
    do_contato.where(inbox_id: @conversation.inbox_id, source_id: id).find do |mensagem|
      @attachments.blank? || !mensagem.content_attributes.to_h.key?(Waha::RichNative::Inbound::MediaFailed::KEY)
    end
  end

  def do_conector?
    inbox = @conversation.inbox
    @user.is_a?(User) && Waha::Trazidas::Oferta.caixa?(inbox) && Waha::Trazidas::Oferta.dono_id(inbox) == @user.id.to_s
  end
end
