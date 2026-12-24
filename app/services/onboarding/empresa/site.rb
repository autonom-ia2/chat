# O site da empresa, lido no primeiro acesso (#4087): a página inicial e, sem CNPJ nela, até 3 páginas onde ele costuma
# estar. O endereço vem de fora: todo download passa pelo SafePageFetcher (guarda de destino e IP conferido).
# O texto é DADO de terceiro: quem o entrega a um modelo o marca assim.
class Onboarding::Empresa::Site
  Nome = Onboarding::Empresa::Nome
  Cnpj = Autonomia::Prospecting::Research::Cnpj
  PRIMEIRA_PAGINA = 3.5
  OUTRAS_PAGINAS = 2.5
  ONDE_FICA_O_CNPJ = %w[contato contact privacidade privacy termos sobre quem-somos empresa institucional].freeze
  MAX_PAGINAS = 3
  # O site que pendura não pode gastar o tempo do cadastro.
  TEMPO = 6
  MAX_CNPJS = 3
  TRECHO = 3000
  # Com menos texto que isto, a página não diz o que a empresa faz (domínio parado, página em construção).
  TEXTO_MINIMO = 300
  DESCRICAO_MINIMA = 60

  # O baixador usa o primeiro endereço que o DNS dá, e a rede do servidor pode não ter IPv6: o IPv4 vem na frente.
  PELO_IPV4 = ->(host) { Resolv.getaddresses(host).sort_by { |ip| ip.include?(':') ? 1 : 0 } }
  SEPARADORES = [' | ', ' - ', ' – ', ' — ', ' • ', ': '].freeze

  attr_reader :dominio, :titulo, :descricao, :trecho, :cnpjs

  # -> Site, ou nil quando nenhum endereço do domínio abre.
  def self.ler(dominio, prazo, segundos: TEMPO)
    prazo = prazo.parte(segundos)
    enderecos = ["https://#{dominio}", "https://www.#{dominio}", "http://#{dominio}"]
    enderecos.each do |endereco|
      pagina = prazo.ate(PRIMEIRA_PAGINA) { baixar(endereco) }
      return new(dominio, pagina, prazo) if pagina
    end
    nil
  end

  def self.baixar(endereco)
    Autonomia::Prospecting::SafePageFetcher.new(resolver: PELO_IPV4).fetch(URI.parse(endereco))
  end

  # O domínio registrado de um endereço ("https://www.loja.com.br/contato" -> "loja.com.br"), ou nil.
  def self.dominio_de(endereco)
    return if endereco.blank?

    texto = endereco.to_s.strip.downcase
    texto = "https://#{texto}" unless texto.include?('://')
    PublicSuffix.domain(URI.parse(texto).host)
  rescue URI::InvalidURIError, PublicSuffix::Error
    nil
  end

  def initialize(dominio, pagina, prazo)
    @dominio = dominio
    @no_proprio_dominio = self.class.dominio_de(pagina.uri.to_s) == dominio
    documento = documento(pagina)
    @titulo_inteiro = documento.at_css('title')&.text.to_s.squish.presence
    @titulo = nome_no_titulo(conteudo(documento, 'og:site_name'))
    @descricao = conteudo(documento, 'description') || conteudo(documento, 'og:description')
    texto = texto(documento)
    @trecho = texto.first(TRECHO)
    @cnpjs = cnpjs_do(texto).presence || cnpjs_das_outras(documento, pagina.uri, prazo)
  end

  # "pneussul.com.br" -> "pneussul".
  def self.rotulo_de(dominio)
    PublicSuffix.parse(dominio).sld
  end

  def rotulo
    self.class.rotulo_de(dominio)
  end

  # O endereço abriu nele mesmo, e não numa página de outro (rede social, registrador, venda de domínio).
  def no_proprio_dominio?
    @no_proprio_dominio
  end

  def diz_o_que_faz?
    trecho.length >= TEXTO_MINIMO || descricao.to_s.length >= DESCRICAO_MINIMA
  end

  # O site é desta empresa? O nome precisa estar no título ou na descrição; o próprio endereço escrito não conta.
  def fala_de?(nome)
    diz_o_que_faz? && [titulo, @titulo_inteiro, descricao].compact.any? { |texto| tem_o_nome?(texto.downcase.gsub(dominio, ' '), nome) }
  end

  private

  def tem_o_nome?(texto, nome)
    procurado = Nome.palavras(nome)
    procurado.join.length >= Nome::MENOR_NOME && ((procurado - Nome.palavras(texto)).empty? || Nome.junto(texto).include?(procurado.join))
  end

  # "Pneus Sul | Pneus em Curitiba" -> "Pneus Sul": o pedaço que combina com o endereço. O nome que a plataforma da loja
  # escreve por conta própria ("VTEX") não combina com nada e fica de fora.
  def nome_no_titulo(nome_do_site)
    pedacos = SEPARADORES.inject([@titulo_inteiro.to_s]) { |lista, separador| lista.flat_map { |parte| parte.split(separador) } }
    opcoes = [nome_do_site, *pedacos].compact_blank
    opcoes.find { |opcao| Nome.bate?(opcao, rotulo) } || pedacos.compact_blank.first || nome_do_site
  end

  def documento(pagina)
    Nokogiri::HTML(pagina.body, nil, pagina.charset.presence || Nokogiri::HTML4::EncodingReader.detect_encoding(pagina.body) || 'UTF-8')
  end

  def conteudo(documento, nome)
    no = documento.at_css("meta[name=\"#{nome}\"], meta[property=\"#{nome}\"]")
    no && no['content'].to_s.squish.presence
  end

  # Um espaço entre os blocos: sem ele, "CNPJ" e o número de células vizinhas grudam.
  def texto(documento)
    documento.css('script, style, noscript, svg, template').remove
    documento.xpath('//body//text()').map(&:text).join(' ').squish
  end

  # O CNPJ pode vir partido por espaços ("12.345.678 / 0001-90"): olha até 3 pedaços seguidos. Só vale com o dígito certo.
  def cnpjs_do(texto)
    pedacos = texto.split
    achados = (1..3).flat_map do |tamanho|
      pedacos.each_cons(tamanho).filter_map do |trio|
        junto = trio.join
        Cnpj.normalize(junto) if tamanho == 1 || junto.include?('/')
      end
    end
    achados.uniq.first(MAX_CNPJS)
  end

  def cnpjs_das_outras(documento, origem, prazo)
    prazo.juntos(outras_paginas(documento, origem)) { |endereco| cnpjs_da_pagina(endereco, prazo) }.flatten.uniq.first(MAX_CNPJS)
  end

  def cnpjs_da_pagina(endereco, prazo)
    pagina = prazo.ate(OUTRAS_PAGINAS) { self.class.baixar(endereco) }
    pagina && cnpjs_do(texto(documento(pagina)))
  end

  def outras_paginas(documento, origem)
    documento.css('a[href]').filter_map do |link|
      endereco = URI.join(origem, link['href'].to_s.strip)
      endereco.fragment = nil
      endereco.to_s if endereco.is_a?(URI::HTTP) && endereco.host == origem.host && costuma_ter_cnpj?(endereco.path.downcase)
    rescue URI::Error
      nil
    end.uniq.first(MAX_PAGINAS)
  end

  def costuma_ter_cnpj?(caminho)
    ONDE_FICA_O_CNPJ.any? { |lugar| caminho.include?(lugar) }
  end
end
