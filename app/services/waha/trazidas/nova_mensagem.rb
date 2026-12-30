# A mensagem trazida (#3326), com a data e o lado dela. Passa pelos mesmos tratamentos da que chega ao vivo
# (Waha::RichNative::Inbound): voz, figurinha, localização e contato saem iguais.
#
# A nossa fica sem autor: quem respondeu pelo celular naquele dia ninguém sabe. `history_import` cala a criação
# (Message#execute_after_create_commit_callbacks), e a marca da importação cala o resto e permite desfazer. O texto entra ao pé da
# letra: um "{{contact.name}}" mandado naquele dia não vira o nome de hoje.
class Waha::Trazidas::NovaMensagem
  include ::FileTypeHelper

  FALTOU = Waha::RichNative::Inbound::MediaFailed
  Citacao = Waha::RichNative::Inbound::Quote

  def initialize(trazida, pacote, conversa)
    @trazida = trazida
    @pacote = pacote
    @conversa = conversa
  end

  def criar!
    mensagem = @conversa.messages.new(
      account_id: @conversa.account_id, inbox_id: @conversa.inbox_id, message_type: @pacote.nossa? ? :outgoing : :incoming,
      sender: (@conversa.contact unless @pacote.nossa?), content: texto, source_id: @pacote.id_curto, created_at: @pacote.data,
      status: @pacote.nossa? ? @pacote.status : :sent, content_attributes: atributos,
      additional_attributes: { Waha::Trazida::CHAVE => @trazida.id }, literal_content: true
    )
    @pacote.arquivos.each do |arquivo|
      mensagem.attachments.build(account_id: @conversa.account_id, file: arquivo, file_type: file_type(arquivo.content_type))
    end
    mensagem.tap(&:save!)
  end

  private

  def texto
    return @pacote.texto if faltou.nil?

    faltou['caption'].presence || FALTOU.notice(@conversa.account, tipo_que_faltou)
  end

  def atributos
    { 'history_import' => true }.merge(@pacote.atributos, eco, aviso_do_arquivo, citada)
  end

  def eco
    @pacote.nossa? ? { 'external_echo' => true } : {}
  end

  # O aviso de sempre, nos dois lados. Ao vivo, o arquivo nosso que falhou vira nota interna, e aqui a conversa ficaria com um buraco.
  def aviso_do_arquivo
    return {} if faltou.nil?

    { FALTOU::KEY => { 'kind' => tipo_que_faltou, 'reason' => 'download_failed', 'at' => @pacote.data.iso8601,
                       'has_caption' => faltou['caption'].present? } }
  end

  def faltou = @pacote.arquivo_que_faltou
  def tipo_que_faltou = FALTOU::KINDS.include?(faltou['kind']) ? faltou['kind'] : FALTOU::DEFAULT_KIND

  # Na mesma conversa, a ligação de sempre; noutra, o trecho.
  def citada
    citacao = @pacote.citacao
    return {} if citacao.nil?

    alvo = alvo_de(citacao)
    return { 'in_reply_to' => alvo.id } if alvo && alvo.conversation_id == @conversa.id

    { Citacao::KEY => alvo ? Citacao.from_target(alvo) : Citacao.from_device(citacao) }
  end

  def alvo_de(citacao)
    do_contato = Message.joins(:conversation).where(conversations: { contact_id: @conversa.contact_id }, inbox_id: @conversa.inbox_id)
                        .where(private: false).where.not(message_type: :activity)
    return do_contato.find_by(id: citacao['message_id']) if citacao['message_id'].present?

    ids = Waha::Trazidas::Pacote.formas_do_id(citacao['wa_id'].to_s, @pacote.chats)
    do_contato.find_by(source_id: ids) if ids.any?
  end
end
