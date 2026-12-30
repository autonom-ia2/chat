# A mensagem do WhatsApp entra no painel uma vez só (#4259). O conector manda em `source_id` o id dela (#4262) e, quando fica sem
# resposta, manda de novo. A segunda recebe a que já existe, sem criar outra nem avisar ninguém. O Messages::MessageBuilder passa
# por aqui; o que não vem do conector, ou vem sem id, segue direto.
class Waha::UmaVezSo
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

  def initialize(user, conversation, params, marcas)
    @user = user
    @conversation = conversation
    @id = params[:source_id].to_s
    @arquivos = params[:attachments]
    @marcas = marcas
  end

  # A que já existe, ou a que o bloco cria.
  def mensagem
    return yield if @id.blank? || !do_conector?

    existente = nil
    achada_ou_criada = Message.transaction do
      Waha::UmaVezSo.travar!(@conversation.inbox_id, @id)
      existente = a_que_ja_existe&.tap { |achada| Waha::MensagemAtrasada.anotar_origem(achada, @marcas) }
      existente || yield
    end
    Waha::UmaVezSo.completar(existente, @arquivos) if existente
    achada_ou_criada
  end

  private

  # Do mesmo contato: a mensagem de lista de transmissão chega a cada pessoa com o mesmo id.
  # A que entrou só com o aviso de que o arquivo faltou não responde pela que traz o arquivo.
  def a_que_ja_existe
    do_contato = Message.unscoped.joins(:conversation).where(conversations: { contact_id: @conversation.contact_id })
    do_contato.where(inbox_id: @conversation.inbox_id, source_id: @id).find do |mensagem|
      @arquivos.blank? || !mensagem.content_attributes.to_h.key?(Waha::RichNative::Inbound::MediaFailed::KEY)
    end
  end

  def do_conector?
    inbox = @conversation.inbox
    @user.is_a?(User) && Waha::Trazidas::Oferta.caixa?(inbox) && Waha::Trazidas::Oferta.dono_id(inbox) == @user.id.to_s
  end
end
