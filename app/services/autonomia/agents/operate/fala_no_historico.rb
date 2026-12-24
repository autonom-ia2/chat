# O que o cliente FALOU nas mensagens anteriores, no lugar de cada uma na conversa que vai ao modelo (#4188). O áudio é transcrito no turno
# em que chega e entra na pergunta; no turno seguinte a mensagem dele ia vazia, e o agente esquecia o pedido.
#
# Só a transcrição já guardada no anexo: nada é transcrito aqui. A fala longa perde o meio, nunca o fim, onde costuma estar o pedido. As
# falas usam o espaço que sobra dos textos, a mais recente primeiro, para não tirar mensagem nenhuma do histórico. Na conversa que já enche
# o teto dele, têm RESERVA: esquecer o que a pessoa acabou de pedir é pior que perder a mensagem mais antiga.
class Autonomia::Agents::Operate::FalaNoHistorico
  AUDIO_TRANSCRITO = ::Autonomia::Agents::Operate::NoMeioDoTurno::AUDIO_TRANSCRITO
  TIPOS = %w[audio video].freeze
  NO_MEIO = ' [...] '.freeze
  # Com menos espaço que isto, o começo e o fim já não dizem nada.
  MINIMO = 200
  # Cerca de um minuto de fala.
  RESERVA = 1_000

  # { id da mensagem => [[id do anexo, o que ela diz], ...] }, das mensagens do cliente. A que ele apagou não é lida, nem o cartão da
  # ligação: a gravação dela tem os dois lados.
  def self.guardadas(mensagens)
    anexos = Attachment.where(message_id: mensagens.select { |mensagem| do_cliente?(mensagem) }.map(&:id), file_type: TIPOS).order(:id)
                       .select { |anexo| falado_em(anexo).present? }
    anexos.group_by(&:message_id).transform_values { |dela| dela.map { |anexo| [anexo.id, falado_em(anexo)] } }
  end

  def self.do_cliente?(mensagem)
    mensagem.incoming? && !mensagem.voice_call? && !mensagem.content_attributes.to_h['deleted_by_contact_at']
  end

  def self.falado_em(anexo) = anexo.meta.to_h['transcribed_text']

  # itens: um por mensagem, na mesma ordem. falas: { id da mensagem => [texto] }.
  def initialize(itens, mensagens, falas)
    @itens = itens
    @mensagens = mensagens
    @falas = falas
    @cortadas = []
  end

  # -> os itens do histórico, com as falas.
  def itens
    @com_as_falas || montar
  end

  # Esta mensagem vai ao modelo, com tudo o que o cliente falou nela?
  def inteira?(id)
    ficam = @mensagens.last(que_cabem(itens).size)
    ficam.any? { |mensagem| mensagem.id == id } && @cortadas.exclude?(id)
  end

  private

  def montar
    sobra = [config::MAX_HISTORY_TOTAL_CHARS - que_cabem(@itens).sum, RESERVA].max
    @com_as_falas = @itens.zip(@mensagens).reverse.map do |item, mensagem|
      com_a_fala(item, mensagem, sobra).tap { |novo| sobra -= tamanho(novo) - tamanho(item) }
    end.reverse
  end

  def com_a_fala(item, mensagem, sobra)
    fala = @falas[mensagem&.id].to_a.map { |texto| "#{AUDIO_TRANSCRITO}#{texto}" }.join("\n")
    return item if fala.empty?

    texto = tamanho(item).zero? ? '' : "#{item[:content]}\n"
    cabe = [config::MAX_HISTORY_ITEM_CHARS - texto.length, sobra - 1].min
    return item.merge(content: "#{texto}#{fala}") if fala.length <= cabe

    @cortadas << mensagem.id
    cabe < MINIMO ? item : item.merge(content: "#{texto}#{pontas(fala, cabe)}")
  end

  # O corte do histórico (PromptParts::Historico), da mais recente para trás. -> o tamanho de cada uma que fica.
  def que_cabem(itens)
    total = 0
    itens.reverse.map { |item| [tamanho(item), config::MAX_HISTORY_ITEM_CHARS].min }
         .take_while { |cada| (total += cada) <= config::MAX_HISTORY_TOTAL_CHARS }
  end

  def tamanho(item) = item[:content].to_s.length

  def pontas(fala, cabe)
    metade = (cabe - NO_MEIO.length) / 2
    "#{fala.first(metade)}#{NO_MEIO}#{fala.last(metade)}"
  end

  def config = ::Autonomia::Agents::Config
end
