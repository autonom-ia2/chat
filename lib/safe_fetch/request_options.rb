class SafeFetch::RequestOptions
  DEFAULTS = {
    method: :get,
    body: nil,
    max_bytes: nil,
    # Teto por tipo anunciado (#3541): { prefixo do Content-Type => bytes }, no lugar de `max_bytes` (SafeFetch::BodyLimit).
    max_bytes_by_content_type: {},
    open_timeout: SafeFetch::DEFAULT_OPEN_TIMEOUT,
    read_timeout: SafeFetch::DEFAULT_READ_TIMEOUT,
    total_timeout: SafeFetch::DEFAULT_TOTAL_TIMEOUT,
    # Quantas vezes o `Net::HTTP` repete um GET que caiu antes do corpo (o `ReadTimeout` esperando os cabeçalhos, a
    # conexão quebrada): nil deixa o padrão dele (1). Cada repetição abre conexão nova e espera o `read_timeout`
    # inteiro de novo, então quem tem prazo para cumprir passa 0 — com 1, o prazo vira o dobro (#2906).
    max_retries: nil,
    max_redirects: SafeFetch::DEFAULT_MAX_REDIRECTS,
    # false: um redirecionamento para outra origem é recusado (`CrossOriginRedirectError`), em vez de
    # seguido com os cabeçalhos sensíveis removidos. O padrão segue, como sempre seguiu.
    cross_origin_redirects: true,
    # Bytes do corpo de uma resposta de erro guardados em `HttpError#body_excerpt`. 0 = nenhum.
    error_body_bytes: 0,
    headers: nil,
    sensitive_headers: [],
    resolver: SafeFetch::DEFAULT_RESOLVER,
    http_basic_authentication: nil,
    allowed_content_type_prefixes: SafeFetch::DEFAULT_ALLOWED_CONTENT_TYPE_PREFIXES,
    allowed_content_types: SafeFetch::DEFAULT_ALLOWED_CONTENT_TYPES,
    validate_content_type: true,
    # Esquemas aceitos em CADA salto (o ssrf_filter confere a lista a cada redirecionamento). nil = http e https.
    schemes: nil,
    # Portas aceitas no endereço pedido e em CADA redirecionamento (ex. [80, 443]). nil = qualquer uma, como sempre.
    allowed_ports: nil,
    # true: o corpo acima de `max_bytes` é cortado no limite (o tempfile traz só o começo) em vez de recusado com
    # `FileTooLargeError`, e o `Content-Length` anunciado não reprova. Para quem só precisa do começo (o <head>).
    truncate_at_max_bytes: false,
    # O proxy de saída (`SafeFetch::Proxy`, #2942): o pedido sai por ele, com a mesma conferência de endereço em cada
    # salto. nil: direto, como sempre. Só com `schemes: %w[https]` (ver `SafeFetch::Proxy.checked`).
    proxy: nil
  }.freeze

  attr_reader :allowed_content_type_prefixes, :allowed_content_types, :body, :body_limit, :error_body_bytes, :headers,
              :http_basic_authentication, :max_redirects, :max_retries, :method, :open_timeout, :read_timeout, :resolver, :schemes,
              :sensitive_headers, :total_timeout, :uri, :url, :allowed_ports

  def initialize(url:, **options)
    config = DEFAULTS.merge(options)
    @url = url
    @uri = parse_and_validate_url!(url)
    @method = normalize_method(config[:method])
    @body = config[:body]
    @headers = normalize_headers(config[:headers])
    @sensitive_headers = normalize_sensitive_headers(config[:sensitive_headers])
    @resolver = config[:resolver]
    @http_basic_authentication = config[:http_basic_authentication]
    @schemes = config[:schemes]&.map(&:to_s)
    @proxy = SafeFetch::Proxy.checked(config[:proxy], schemes: @schemes, uri: @uri)
    apply_limits(config)
    apply_body_limit(config)
    apply_content_type_rules(config)
  end

  def filename
    @filename ||= decoded_basename.presence || "download-#{Time.current.to_i}-#{SecureRandom.hex(4)}"
  end

  def request_options
    options = {
      headers: headers,
      body: body,
      request_proc: request_proc,
      resolver: resolver,
      sensitive_headers: sensitive_headers,
      max_redirects: max_redirects,
      http_options: http_options
    }
    schemes ? options.merge(scheme_whitelist: schemes) : options
  end

  def validate_content_type?
    @validate_content_type
  end

  def follow_redirects?
    max_redirects.positive?
  end

  def cross_origin_redirects?
    @cross_origin_redirects
  end

  def truncate_at_max_bytes?
    @truncate_at_max_bytes
  end

  # A porta do destino de um 3xx está na lista? O destino é lido sobre o endereço do salto atual, como o
  # ssrf_filter o monta: caminho "/x" herda host e porta; "//host:porta/x" troca os dois. Sem lista,
  # qualquer porta (o comportamento de sempre).
  def allowed_port_location?(location)
    return true if allowed_ports.nil?

    allowed_ports.include?(resolve_location(location).port)
  rescue URI::InvalidURIError
    false
  end

  # O destino de um 3xx é da mesma origem do endereço pedido? Lido sobre o salto atual (ver acima), para
  # que "//outro.host/x" (sem esquema, outro host) não passe por caminho relativo.
  def same_origin_location?(location)
    destino = resolve_location(location)
    # Host e esquema não diferenciam maiúsculas: `https://API.x.com` e `https://api.x.com` são a mesma origem.
    destino.scheme.to_s.casecmp?(uri.scheme.to_s) && destino.hostname.to_s.casecmp?(uri.hostname.to_s) &&
      destino.port == uri.port
  rescue URI::InvalidURIError
    false
  end

  private

  def http_options
    timeouts = { open_timeout: bounded_by_total(open_timeout), read_timeout: bounded_by_total(read_timeout) }
    timeouts = timeouts.merge(max_retries: max_retries) unless max_retries.nil?
    @proxy ? timeouts.merge(@proxy.http_options) : timeouts
  end

  # Caminho relativo sem barra ("outra") não é montado pelo ssrf_filter: recusado aqui, como antes do #1702.
  def resolve_location(location)
    destino = URI.parse(location.to_s)
    raise URI::InvalidURIError, 'relative location without leading slash' if destino.relative? && !location.to_s.start_with?('/')

    URI.join(uri.to_s, location.to_s)
  end

  def apply_limits(config)
    @open_timeout = config[:open_timeout]
    @read_timeout = config[:read_timeout]
    @total_timeout = normalize_total_timeout(config[:total_timeout])
    @max_redirects = normalize_max_redirects(config[:max_redirects])
    @max_retries = normalize_max_retries(config[:max_retries])
    @cross_origin_redirects = config[:cross_origin_redirects] != false
    @error_body_bytes = [config[:error_body_bytes].to_i, 0].max
    @allowed_ports = config[:allowed_ports]&.map(&:to_i)
    @truncate_at_max_bytes = config[:truncate_at_max_bytes] == true
    raise SafeFetch::UnsafeUrlError, "port #{uri.port} not allowed" if @allowed_ports&.exclude?(uri.port)
  end

  def apply_body_limit(config)
    @body_limit = SafeFetch::BodyLimit.new(max_bytes: config[:max_bytes], by_content_type: config[:max_bytes_by_content_type])
  end

  def apply_content_type_rules(config)
    @allowed_content_type_prefixes = Array(config[:allowed_content_type_prefixes])
    @allowed_content_types = Array(config[:allowed_content_types])
    @validate_content_type = config[:validate_content_type]
  end

  # Um prazo (`total_timeout`) menor que os tetos por operação tem de valer já na conexão e na espera
  # pelos cabeçalhos, que acontecem antes de o `Fetcher` receber a resposta e poder apertar o socket.
  # Aqui ele vale como TETO POR OPERAÇÃO, não como saldo: cabeçalhos que gotejam abaixo dele evadem
  # (ressalva registrada, ver `SafeFetch::Deadline`).
  def bounded_by_total(timeout)
    return timeout if total_timeout.nil?
    return total_timeout if timeout.nil?

    [timeout, total_timeout].min
  end

  def normalize_total_timeout(value)
    return value if value.nil? || (value.is_a?(Numeric) && value.positive?)

    raise ArgumentError, "total_timeout must be a positive number or nil, got #{value.inspect}"
  end

  def normalize_max_redirects(value)
    return value if value.is_a?(Integer) && value >= 0

    raise ArgumentError, "max_redirects must be a non-negative Integer, got #{value.inspect}"
  end

  def normalize_max_retries(value)
    return value if value.nil? || (value.is_a?(Integer) && value >= 0)

    raise ArgumentError, "max_retries must be nil or a non-negative Integer, got #{value.inspect}"
  end

  # Upstream #16788: the file name of a download comes percent-decoded. A name that does not decode to valid text, or
  # that carries a control character, keeps the raw form (no regex, #3617).
  def decoded_basename
    raw = File.basename(uri.path)
    decoded = URI.decode_uri_component(raw)
    decoded.valid_encoding? && decoded.each_char.none? { |char| control_character?(char) } ? decoded : raw
  end

  def control_character?(char)
    code = char.ord
    code < 32 || (127..159).cover?(code)
  end

  def parse_and_validate_url!(value)
    parsed_uri = URI.parse(value)
    raise SafeFetch::InvalidUrlError, 'scheme must be http or https' unless parsed_uri.is_a?(URI::HTTP) || parsed_uri.is_a?(URI::HTTPS)
    raise SafeFetch::InvalidUrlError, 'missing host' if parsed_uri.host.blank?

    parsed_uri
  end

  def normalize_method(value)
    http_method = value.to_s.downcase.to_sym
    return http_method if SsrfFilter::VERB_MAP.key?(http_method)

    raise SafeFetch::UnsupportedMethodError, "unsupported method: #{value}"
  end

  def normalize_headers(value)
    value&.to_h
  end

  def normalize_sensitive_headers(value)
    (SafeFetch::DEFAULT_SENSITIVE_HEADERS + Array(value)).map { |header| header.to_s.downcase }.uniq
  end

  def request_proc
    proc do |request|
      credentials = http_basic_authentication.presence || basic_authentication_for(request.uri)
      request.basic_auth(*credentials) if credentials.present?
    end
  end

  def basic_authentication_for(request_uri)
    uri_basic_authentication(request_uri) || original_uri_basic_authentication(request_uri)
  end

  def original_uri_basic_authentication(request_uri)
    return unless same_origin?(request_uri, uri)

    uri_basic_authentication(uri)
  end

  def same_origin?(request_uri, other_uri)
    request_uri.scheme == other_uri.scheme && request_uri.hostname == other_uri.hostname && request_uri.port == other_uri.port
  end

  def uri_basic_authentication(value)
    return if value.user.blank?

    [
      URI.decode_uri_component(value.user),
      URI.decode_uri_component(value.password.to_s)
    ]
  end
end
