# #3543 — a leitura educada de um site (decisão do Rodrigo, 10/12/2026: o robots.txt não limita a leitura, e em troca a
# leitura é educada):
# - uma página por vez, com INTERVALO entre um pedido e outro;
# - User-Agent honesto, o mesmo da página colada (Link::USER_AGENT), que não se passa por navegador;
# - 429 e 503 são o site pedindo pausa: com Retry-After curto (até ESPERA_CURTA), espera e tenta de novo uma vez; mais
#   longo, ou sem ele, a leitura para ali (Site), e o Retry-After vira a hora da nova tentativa. Depois da pausa, esta busca
#   não pede mais nada ao site (nem o sitemap, nem o robots.txt): toda resposta seguinte é a mesma pausa;
# - toda página passa pelo SafeFetch (guarda de rede interna a cada salto, teto de bytes, prazo) e não segue
#   redirecionamento para outro host.
# A resposta é só o que a leitura precisa saber: :pagina (com o corpo), :ignorar (não é página do site: 404, 410, outro
# tipo, outro host), :caiu (não abriu agora) ou :pausa (o site pediu pausa, com quantos segundos).
class Autonomia::Agents::Knowledge::Processors::Site::Busca
  LINK = Autonomia::Agents::Knowledge::Processors::Link
  INTERVALO = 1 # segundo entre dois pedidos ao mesmo site
  PRAZO_DA_PAGINA = 30
  ESPERA_CURTA = 15
  PEDIU_PAUSA = [429, 503].freeze
  NAO_EXISTE = [404, 410].freeze
  # O sitemap e o robots.txt são XML e texto; as páginas do site, só HTML.
  TIPOS_DA_PAGINA = %w[text/html application/xhtml+xml].freeze
  TIPOS_DO_SITEMAP = %w[application/xml text/xml text/plain].freeze

  Resposta = Data.define(:tipo, :corpo, :content_type, :charset, :url, :segundos) do
    def initialize(tipo:, corpo: nil, content_type: nil, charset: nil, url: nil, segundos: nil)
      super
    end
  end

  def pagina(url)
    com_espera_curta(url, TIPOS_DA_PAGINA)
  end

  # O texto do sitemap ou do robots.txt; nil quando não abriu (qualquer motivo: sem ele, a leitura segue pelos links).
  def arquivo(url)
    resposta = com_espera_curta(url, TIPOS_DO_SITEMAP)
    resposta.corpo if resposta.tipo == :pagina
  end

  # Separado para o spec não esperar de verdade.
  def esperar(segundos)
    sleep(segundos)
  end

  private

  # A pausa curta vale para qualquer pedido (página, sitemap ou robots.txt): espera e pede de novo uma vez. Só a pausa
  # que continua, a longa ou a sem Retry-After para a busca.
  def com_espera_curta(url, tipos)
    resposta = uma_vez(url, tipos)
    if espera_curta?(resposta)
      esperar(resposta.segundos)
      resposta = uma_vez(url, tipos)
    end
    pausar(resposta)
  end

  def espera_curta?(resposta)
    resposta.tipo == :pausa && @pausa.nil? && resposta.segundos.present? && resposta.segundos <= ESPERA_CURTA
  end

  def pausar(resposta)
    @pausa ||= resposta if resposta.tipo == :pausa
    resposta
  end

  def uma_vez(url, tipos)
    return @pausa if @pausa

    esperar(INTERVALO) if @ja_pediu
    @ja_pediu = true
    buscar(url, tipos)
  rescue SafeFetch::HttpError => e
    falha_http(e)
  rescue SafeFetch::CrossOriginRedirectError, SafeFetch::UnsafeUrlError, SafeFetch::InvalidUrlError,
         SafeFetch::UnsupportedContentTypeError
    Resposta.new(tipo: :ignorar)
  rescue SafeFetch::Error
    Resposta.new(tipo: :caiu)
  end

  def buscar(url, tipos)
    SafeFetch.fetch(url, max_bytes: LINK::MAX_BYTES, total_timeout: PRAZO_DA_PAGINA, cross_origin_redirects: false,
                         headers: { 'User-Agent' => LINK::USER_AGENT }, allowed_content_type_prefixes: [],
                         allowed_content_types: tipos) do |result|
      Resposta.new(tipo: :pagina, corpo: result.tempfile.read, content_type: result.content_type, charset: result.charset,
                   url: result.url)
    end
  end

  def falha_http(erro)
    return Resposta.new(tipo: :pausa, segundos: segundos(erro.retry_after)) if PEDIU_PAUSA.include?(erro.status)

    Resposta.new(tipo: NAO_EXISTE.include?(erro.status) ? :ignorar : :caiu)
  end

  # Retry-After em segundos ("120") ou numa data HTTP ("Wed, 21 Oct 2026 07:28:00 GMT"). Sem ele, ou ilegível, nil: a
  # leitura usa a espera padrão.
  def segundos(retry_after)
    return if retry_after.blank?
    return retry_after.to_i if retry_after.strip.each_char.all? { |caractere| caractere.between?('0', '9') }

    [(Time.httpdate(retry_after) - Time.current).ceil, 0].max
  rescue ArgumentError
    nil
  end
end
