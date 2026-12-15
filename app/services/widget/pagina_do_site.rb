# #3930 — abre a página do site do canal e diz se o código do chat está no HTML dela. Devolve só um de quatro resultados: nada
# do que a página traz, nem o IP, nem o erro técnico sai daqui (o log leva o canal, o resultado e a classe do erro).
#
# O endereço foi escrito por uma pessoa e quem o abre é o nosso servidor, então tudo passa pelo SafeFetch: endereço interno
# é recusado em cada salto, e a conexão vai para o IP que foi conferido. Somam-se aqui a régua da rede interna (que vale
# também com SAFE_FETCH_ALLOW_PRIVATE_NETWORK ligado), só as portas 80 e 443, só HTML, poucos saltos, nenhuma repetição,
# usuário e senha retirados do endereço e um prazo de parede.
#
# Não achar o código não prova que ele falta: posto pelo Google Tag Manager, ele só existe depois que a página roda.
class Widget::PaginaDoSite
  NA_PAGINA = 'codigo_na_pagina'.freeze
  DE_OUTRO_CANAL = 'codigo_de_outro_canal'.freeze
  NAO_ACHAMOS = 'nao_achamos'.freeze
  NAO_ABRIU = 'nao_abriu'.freeze

  # O código fica no fim da página, então o teto precisa caber a página inteira. As dos construtores de site (Wix,
  # Elementor) passam de 1 MB de HTML; 3 MB as cobre, e o que passar disso é cortado, não recusado.
  MAX_BYTES = 3.megabytes
  # O `total_timeout` do SafeFetch não cobre o DNS nem cabeçalhos que chegam aos poucos (SafeFetch::Deadline). O prazo de
  # parede cobre tudo, como no Autonomia::Prospecting::SafePageFetcher, e só envolve a rede, nunca o banco nem o Redis.
  PRAZO = 15
  PRAZO_DA_LEITURA = 12
  # Chamado a cada salto, com o filtro do SafeFetch ligado ou não: o endereço de um chat de site é sempre público.
  SO_REDE_PUBLICA = proc do |nome|
    ips = SafeFetch::DEFAULT_RESOLVER.call(nome)
    raise SafeFetch::UnsafeUrlError, 'internal address' if ips.any? { |ip| Rede::EnderecoInterno.ip?(ip) }

    ips
  end
  OPCOES = {
    resolver: SO_REDE_PUBLICA,
    max_bytes: MAX_BYTES, truncate_at_max_bytes: true,
    open_timeout: 3, read_timeout: 8, total_timeout: PRAZO_DA_LEITURA,
    max_redirects: 3, max_retries: 0, allowed_ports: [80, 443],
    allowed_content_type_prefixes: [], allowed_content_types: %w[text/html application/xhtml+xml],
    headers: { 'User-Agent' => 'Chat2You-SiteCheck/1.0', 'Accept' => 'text/html,application/xhtml+xml' }
  }.freeze

  # Classe própria, fora da família do Timeout::Error, que o Net::HTTP trata por dentro.
  class PrazoEsgotado < StandardError; end

  # O que pode sair de um site de fora além do que o SafeFetch já traduz. Erro fora desta lista é defeito nosso e sobe.
  FALHAS = [SafeFetch::Error, PrazoEsgotado, SocketError, SystemCallError, IOError, Timeout::Error, OpenSSL::SSL::SSLError,
            Net::HTTPBadResponse, Net::HTTPHeaderSyntaxError, Net::ProtocolError, Zlib::Error, IPAddr::Error, URI::Error].freeze
  NAO_E_ENDERECO = [Addressable::URI::InvalidURIError, *EmailConexao::Descoberta::NAO_CONVERTE].freeze

  SDK = '/packs/js/sdk.js'.freeze
  CHAVE_DO_TOKEN = 'websiteToken'.freeze

  def initialize(web_widget)
    @web_widget = web_widget
  end

  def conferir
    resultado = ler(baixar)
    Rails.logger.info("[conferencia_do_site] canal=#{@web_widget.id} resultado=#{resultado}")
    resultado
  rescue *FALHAS => e
    Rails.logger.info("[conferencia_do_site] canal=#{@web_widget.id} resultado=#{NAO_ABRIU} motivo=#{e.class}")
    NAO_ABRIU
  end

  private

  # O website_url é texto livre: sem esquema vale https, como na tela. Domínio com acento vira a forma que o DNS entende.
  def endereco
    escrito = @web_widget.website_url.to_s.strip
    escrito = "https://#{escrito}" unless escrito.include?('://')
    Addressable::URI.parse(escrito).normalize.omit(:userinfo, :fragment).to_s
  rescue *NAO_E_ENDERECO
    raise SafeFetch::InvalidUrlError
  end

  def baixar
    url = endereco
    Timeout.timeout(PRAZO, PrazoEsgotado) do
      SafeFetch.fetch(url, **OPCOES) { |pagina| pagina.tempfile.read }
    end
  end

  # Só os <script> contam: código num comentário ou escrito no texto da página não roda.
  # Página cortada nunca diz "de outro canal": o código certo pode estar na parte que ficou de fora.
  def ler(html)
    # A maioria das páginas para aqui: sem nenhuma pista do código, não vale montar o documento inteiro na memória.
    return NAO_ACHAMOS if [@web_widget.website_token, CHAVE_DO_TOKEN].none? { |pista| html.include?(pista) }

    scripts = scripts_da(html)
    return NA_PAGINA if scripts.any? { |script| script.include?(@web_widget.website_token) }

    html.bytesize < MAX_BYTES && codigo_de_outro?(scripts) ? DE_OUTRO_CANAL : NAO_ACHAMOS
  end

  # O que se procura é ASCII. Lida byte a byte (ISO-8859-1), a página não é interrompida por um acento mal codificado.
  def scripts_da(html)
    Nokogiri::HTML(html, nil, 'ISO-8859-1').css('script').map { |script| "#{script['src']} #{script.text}" }
  end

  # O SDK desta plataforma está na página, e um token escrito ali também (o de outro canal, porque o deste não está). Só o
  # SDK, com o token vindo de uma variável ou de fora do HTML, não diz de quem é o código: pode ser o certo.
  def codigo_de_outro?(scripts)
    plataforma = ENV.fetch('FRONTEND_URL', '').delete_suffix('/')
    return false if plataforma.blank?

    scripts.any? { |script| script.include?(plataforma) && script.include?(SDK) } &&
      scripts.any? { |script| token_escrito?(script) }
  end

  # `websiteToken: 'abc'`, com a chave entre aspas ou não.
  def token_escrito?(script)
    script.split(CHAVE_DO_TOKEN).drop(1).any? do |resto|
      valor = resto.delete_prefix('"').delete_prefix("'").lstrip
      valor.start_with?(':') && valor.delete_prefix(':').lstrip.start_with?('"', "'")
    end
  end
end
