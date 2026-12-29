# Uma mensagem do histórico, como o conector a entrega (#3326): o JSON do campo `message_content` e os arquivos em `attachments`.
#
#   { id, sent_at, from_me, status, content, media_missing: { kind, caption },
#     quote: { message_id, wa_id, body, from_me, has_media },
#     contact: { chat_id, jid, lid, phone_number, name }, content_attributes: { waha_* } }
#
# `id` é o do WhatsApp por extenso ("true_<chat>_<id>"), e `sent_at`, a hora dela em segundos.
class Waha::Trazidas::Pacote
  include ::FileTypeHelper

  class Ilegivel < StandardError; end

  # O arquivo sobe dentro do pedido, que tem 15 segundos e ocupa uma das poucas linhas do servidor web. O conector recebe este
  # limite e nem manda o maior. Se mandar, a mensagem entra com o aviso no lugar dele.
  MAIOR_ARQUIVO = 40.megabytes

  # Do que o conector acrescenta ao vivo, só o que descreve a própria mensagem. Reação, edição, voto, apagada e ligação mudam
  # outra mensagem, e a visualização única que abriu depois mexe no aviso antigo.
  ATRIBUTOS = (Waha::RichNative::Inbound::TRANSFORMING.keys -
               %w[waha_media_failed waha_quote waha_view_once_resolved waha_context]).freeze
  # Do contexto, só "encaminhada": a troca do tempo das mensagens temporárias cria uma linha com a data de agora.
  CONTEXTO = %w[forwarded forwarding_score].freeze
  STATUS = %w[sent delivered read].freeze
  GRUPO = '@g.us'.freeze
  # Status, lista de transmissão e canal não são conversa com cliente.
  CANAIS = %w[@broadcast @newsletter].freeze
  MARCAS_DO_ID = %w[true_ false_].freeze

  attr_reader :arquivos

  def initialize(mensagem, arquivos)
    @dados = mensagem.is_a?(String) ? JSON.parse(mensagem) : mensagem.to_h
    raise Ilegivel unless @dados.is_a?(Hash)

    @dados = @dados.deep_stringify_keys
    @grandes, @arquivos = Array(arquivos).compact_blank.partition { |arquivo| arquivo.size > MAIOR_ARQUIVO }
  rescue JSON::ParserError
    raise Ilegivel
  end

  def id = @dados['id'].to_s
  def nossa? = @dados['from_me'] == true
  def texto = @dados['content'].to_s.presence
  def status = STATUS.include?(@dados['status']) ? @dados['status'] : 'delivered'
  def data = @data ||= Time.zone.at(Integer(@dados['sent_at'].to_s, 10, exception: false) || 0)
  def citacao = hash_de('quote').presence
  def arquivo_que_faltou = hash_de('media_missing').presence || grande_demais
  def contato = hash_de('contact')
  def chat_id = contato['chat_id'].to_s
  def identificada? = id.present? && chat_id.present?
  def grupo? = chat_id.end_with?(GRUPO)
  def canal? = CANAIS.any? { |fim| chat_id.end_with?(fim) }

  # Os nomes por que o chat é conhecido no WhatsApp. O telefone e o código interno trocam com o tempo.
  def chats
    [chat_id, contato['jid'], contato['lid']].map(&:to_s).compact_blank.uniq
  end

  # O que fica no `source_id`: o mesmo que o conector manda na mensagem ao vivo (#4262).
  def id_curto = self.class.id_curto(id)

  # A mesma mensagem pode estar gravada por extenso, com qualquer um dos nomes do chat, ou só com o id.
  def ids_possiveis
    self.class.formas_do_id(id, chats)
  end

  def self.formas_do_id(id, chats)
    curto = id_curto(id)
    [id, curto, *chats.flat_map { |chat| MARCAS_DO_ID.map { |marca| "#{marca}#{chat}_#{curto}" } }].compact_blank.uniq
  end

  # "true_5511999999999@c.us_3EB0AB" → "3EB0AB". No grupo, quem mandou vem no fim, e o id é o terceiro pedaço.
  def self.id_curto(id)
    MARCAS_DO_ID.any? { |marca| id.start_with?(marca) } ? id.split('_', 4)[2].to_s : id
  end

  def atributos
    vindos = hash_de('content_attributes')
    contexto = vindos['waha_context'].is_a?(Hash) ? vindos['waha_context'].slice(*CONTEXTO).presence : nil
    vindos.slice(*ATRIBUTOS).merge({ 'waha_context' => contexto }.compact)
  end

  def vazia?
    texto.nil? && arquivos.empty? && arquivo_que_faltou.nil? && atributos.except('waha_context', 'waha_media').empty?
  end

  private

  def grande_demais
    { 'kind' => file_type(@grandes.first.content_type).to_s, 'caption' => texto } if @grandes.any?
  end

  def hash_de(chave)
    @dados[chave].is_a?(Hash) ? @dados[chave] : {}
  end
end
