# #3793 (PR 4): lê a configuração de e-mail no formato do Thunderbird (config-v1.1.xml), a que o próprio domínio
# publica (o cPanel publica sozinho) e a da base do Thunderbird. Devolve nil quando não há configuração com IMAP e
# SMTP cifrados e com senha; o endereço vem de fora, então só passa nome de servidor e porta que fazem sentido.
class EmailConexao::Autoconfig
  BASE_DO_THUNDERBIRD = 'https://autoconfig.thunderbird.net/v1.1/'.freeze
  TETO_DE_BYTES = 64.kilobytes
  PRAZO = 3
  SEGURANCAS = { 'SSL' => 'ssl', 'STARTTLS' => 'starttls' }.freeze
  LOGINS = { '%EMAILADDRESS%' => 'email', '%EMAILLOCALPART%' => 'parte_local' }.freeze
  # OAuth2 sozinho não serve: quem só entra por OAuth (Google, Microsoft) a lista já resolveu pelo MX.
  SENHAS = %w[password-cleartext password-encrypted].freeze

  # true quando alguma leitura caiu por falha de rede (prazo, conexão): a resposta "não achei" não é definitiva.
  def falhou?
    @falhou == true
  end

  def do_dominio(dominio, dominio_do_email = dominio)
    ler("https://autoconfig.#{dominio}/mail/config-v1.1.xml", dominio_do_email) ||
      ler("https://#{dominio}/.well-known/autoconfig/mail/config-v1.1.xml", dominio_do_email)
  end

  def do_thunderbird(dominio, dominio_do_email = dominio)
    ler("#{BASE_DO_THUNDERBIRD}#{dominio}", dominio_do_email)
  end

  def ler(url, dominio_do_email)
    xml = buscar(url)
    xml && interpretar(xml, dominio_do_email)
  end

  def interpretar(xml, dominio_do_email)
    # O padrão do Nokogiri não busca nada na rede nem expande entidades (NONET, sem NOENT).
    doc = Nokogiri::XML(xml)
    doc.remove_namespaces!
    entrada = ponto(doc.xpath('//incomingServer[@type="imap"]'), dominio_do_email)
    saida = ponto(doc.xpath('//outgoingServer[@type="smtp"]'), dominio_do_email)
    return unless entrada && saida

    servidor = EmailConexao::Provedores.servidor(entrada.except(:login), saida.except(:login),
                                                 login: entrada[:login], login_da_saida: saida[:login])
    { nome: doc.at_xpath('//emailProvider/displayName')&.text.to_s.strip.first(60).presence, servidor: servidor }
  end

  private

  # O `Timeout` cobre o que o prazo do SafeFetch não cobre (DNS do site, cabeçalhos que chegam aos poucos).
  def buscar(url)
    Timeout.timeout(PRAZO + 1) do
      SafeFetch.fetch(url, max_bytes: TETO_DE_BYTES, total_timeout: PRAZO, open_timeout: 2, read_timeout: PRAZO,
                           max_retries: 0, max_redirects: 2, validate_content_type: false, schemes: %w[https]) do |resultado|
        resultado.tempfile.read
      end
    end
  # Endereço que não existe ou que responde com erro é um "não tem" definitivo; prazo e conexão caída, não.
  rescue SafeFetch::HttpError, SafeFetch::InvalidUrlError, SafeFetch::UnsafeUrlError, SafeFetch::CrossOriginRedirectError
    nil
  rescue SafeFetch::Error, Timeout::Error, Net::HTTPBadResponse
    @falhou = true
    nil
  end

  # O primeiro servidor cifrado e com senha, com o nome do servidor trocado pelo domínio do e-mail onde o
  # arquivo usa a marca do Thunderbird.
  def ponto(servidores, dominio_do_email)
    servidores.lazy.filter_map { |servidor| ponto_valido(servidor, dominio_do_email) }.first
  end

  def ponto_valido(servidor, dominio_do_email)
    seguranca = SEGURANCAS[texto(servidor, 'socketType')]
    return unless seguranca && servidor.xpath('authentication').map { |no| no.text.strip }.intersect?(SENHAS)

    endereco = texto(servidor, 'hostname').downcase.sub('%emaildomain%', dominio_do_email)
    porta = texto(servidor, 'port').to_i
    return unless EmailConexao::Descoberta.nome_de_servidor?(endereco) && porta.between?(1, 65_535)

    { endereco: endereco, porta: porta, seguranca: seguranca, login: LOGINS.fetch(texto(servidor, 'username'), 'email') }
  end

  def texto(servidor, campo)
    servidor.at_xpath(campo)&.text.to_s.strip
  end
end
