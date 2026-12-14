# #3543 — os endereços do site lido inteiro (Processors::Site): o mesmo endereço escrito de jeitos diferentes vira um só, e
# só entra a página do mesmo site, abaixo do caminho que a pessoa colou. Tudo pelo URI do Ruby, sem expressão regular.
module Autonomia::Agents::Knowledge::Processors::Site::Enderecos
  module_function

  WWW = 'www.'.freeze
  BARRA = '/'.freeze
  # A extensão que ainda é página; sem extensão também é. O resto (PDF, imagem, planilha) fica de fora sem ser pedido.
  EXTENSOES_DE_PAGINA = %w[.html .htm .xhtml .php .asp .aspx .jsp .shtml].freeze

  # A página de entrada de uma pasta: "/guias/index.html" é "/guias".
  INDICES = %w[index.html index.htm index.php].freeze

  # A CHAVE da página, para não ler a mesma duas vezes: o endereço limpo (ver `limpar`) com o caminho sem a barra do fim e
  # sem o index.html (a raiz fica "/"). Não é o endereço para pedir: "/sobre/" e "/sobre" são a mesma chave, e o site que
  # mora em "/sobre/" pode mandar "/sobre" para outro lugar (#3665). Relativo, contra `base`. nil quando não é uma página
  # http(s).
  def normalizar(endereco, base = nil)
    montar(uri_de(endereco, base)) { |uri| caminho_sem_barra(uri.path) }
  rescue URI::Error, ArgumentError
    nil
  end

  # O endereço PARA PEDIR: como veio no link ou no sitemap, com a barra do fim, só sem âncora e sem parâmetros (o utm do
  # Instagram, o "?ref=menu"). Relativo, contra `base`. nil quando não é uma página http(s).
  def limpar(endereco, base = nil)
    montar(uri_de(endereco, base)) { |uri| uri.path.presence || BARRA }
  rescue URI::Error, ArgumentError
    nil
  end

  def montar(uri)
    return unless uri.is_a?(URI::HTTP) && uri.host.present? && uri.userinfo.blank?

    porta = uri.port unless uri.port == uri.default_port
    URI::Generic.build(scheme: uri.scheme, host: uri.host.downcase, port: porta, path: yield(uri)).to_s
  end

  # O endereço com acento ("/página") vira o escrito com %; o relativo, contra a base.
  def uri_de(endereco, base)
    texto = endereco.to_s.strip
    texto = URI::RFC2396_PARSER.escape(texto) unless texto.ascii_only?
    base ? URI.join(base, texto) : URI.parse(texto)
  end

  def caminho(endereco)
    URI.parse(endereco).path.presence || BARRA
  end

  # hub2you.ai e www.hub2you.ai são o mesmo site.
  def site(endereco)
    URI.parse(endereco).host.to_s.delete_prefix(WWW)
  end

  # O endereço no esquema e no host da página colada (o sitemap que lista hub2you.ai num site que mora em
  # www.hub2you.ai): a busca não segue redirecionamento para outro host, e o endereço trocado cairia nessa recusa.
  def no_host_de(endereco, raiz)
    uri = URI.parse(endereco)
    base = URI.parse(raiz)
    URI::Generic.build(scheme: base.scheme, host: base.host, port: (base.port unless base.port == base.default_port),
                       path: uri.path).to_s
  end

  # Abaixo do caminho colado: site.com/guias → /guias e /guias/...; a raiz cobre o site todo.
  def abaixo?(endereco, prefixo)
    atual = caminho(endereco)
    prefixo == BARRA || atual == prefixo || atual.start_with?("#{prefixo}#{BARRA}")
  end

  def pagina?(endereco)
    extensao = File.extname(caminho(endereco)).downcase
    extensao.empty? || EXTENSOES_DE_PAGINA.include?(extensao)
  end

  # A ordem da leitura: os caminhos mais curtos primeiro (as páginas do menu), os mais fundos (o post do blog) por último.
  def ordem(enderecos)
    enderecos.sort_by { |endereco| [partes(endereco).size, caminho(endereco)] }
  end

  # A última parte do caminho como está ("whatsapp-oficial"), sem inventar maiúscula; vazio na raiz.
  def slug(endereco)
    URI.decode_uri_component(partes(endereco).last.to_s)
  rescue ArgumentError, URI::Error
    partes(endereco).last.to_s
  end

  def partes(endereco)
    caminho(endereco).split(BARRA).reject(&:empty?)
  end

  def caminho_sem_barra(caminho)
    caminho = caminho.presence || BARRA
    indice = INDICES.find { |nome| caminho.downcase.end_with?("#{BARRA}#{nome}") }
    caminho = caminho[0...-indice.length] if indice
    caminho = caminho.delete_suffix(BARRA) while caminho.length > 1 && caminho.end_with?(BARRA)
    caminho
  end
end
