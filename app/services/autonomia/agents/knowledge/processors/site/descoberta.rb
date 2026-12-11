# #3543 — quais páginas do site ler, além da colada (escopo da Issue #3543):
# - primeiro o sitemap (/sitemap.xml ou o que o robots.txt declara; o índice de sitemaps, até SITEMAPS_DO_INDICE deles);
# - sem sitemap (ou sem nada dele abaixo do caminho), os links da própria página colada;
# - só o mesmo site, abaixo do caminho colado, só página (sem âncora, sem parâmetro, sem PDF ou imagem);
# - profundidade 1: as páginas da lista, nunca os links delas.
# O robots.txt é lido só para achar o sitemap: ele não limita a leitura (decisão do Rodrigo, 10/12/2026).
class Autonomia::Agents::Knowledge::Processors::Site::Descoberta
  ENDERECOS = Autonomia::Agents::Knowledge::Processors::Site::Enderecos
  SITEMAPS_DO_INDICE = 3
  # Teto de endereços lidos de um sitemap (o arquivo já tem o teto de bytes da busca).
  MAXIMO_DO_SITEMAP = 5_000
  SITEMAP_NO_ROBOTS = 'sitemap:'.freeze

  def initialize(busca, raiz:)
    @busca = busca
    @raiz = raiz
    @prefixo = ENDERECOS.caminho(raiz)
  end

  # Os endereços para pedir, na ordem da leitura, sem a página colada: como vieram (com a barra do fim, #3665), um por
  # página (a chave é o normalizado). `links_da_pagina` já vêm absolutos e limpos (Site).
  def candidatos(links_da_pagina)
    lista = do_site(enderecos_do_sitemap).presence || do_site(links_da_pagina)
    ENDERECOS.ordem(lista)
  end

  private

  def do_site(enderecos)
    site = ENDERECOS.site(@raiz)
    enderecos.compact.select { |endereco| ENDERECOS.site(endereco) == site }
             .map { |endereco| ENDERECOS.no_host_de(endereco, @raiz) }
             .uniq { |endereco| ENDERECOS.normalizar(endereco) }
             .select { |endereco| ENDERECOS.abaixo?(endereco, @prefixo) && ENDERECOS.pagina?(endereco) }
             .reject { |endereco| ENDERECOS.normalizar(endereco) == @raiz }
  end

  def enderecos_do_sitemap
    locais = locais_do_sitemap(origem('/sitemap.xml'))
    locais = sitemaps_do_robots.lazy.map { |sitemap| locais_do_sitemap(sitemap) }.find(&:present?) if locais.blank?
    Array(locais).filter_map { |local| ENDERECOS.limpar(local) }
  end

  # O índice de sitemaps aponta outros sitemaps: lê até SITEMAPS_DO_INDICE deles, do mesmo site, sem descer mais.
  def locais_do_sitemap(endereco, indice: true)
    xml = Nokogiri::XML(@busca.arquivo(endereco).to_s)
    xml.remove_namespaces!
    paginas = xml.xpath('//url/loc').map { |loc| loc.text.strip }
    return paginas.first(MAXIMO_DO_SITEMAP) if paginas.any? || !indice

    sitemaps_do_indice(xml).flat_map { |sitemap| locais_do_sitemap(sitemap, indice: false) }.first(MAXIMO_DO_SITEMAP)
  end

  def sitemaps_do_indice(xml)
    xml.xpath('//sitemap/loc').filter_map { |loc| ENDERECOS.normalizar(loc.text) }
       .select { |sitemap| ENDERECOS.site(sitemap) == ENDERECOS.site(@raiz) }
       .first(SITEMAPS_DO_INDICE)
  end

  # As linhas "Sitemap: https://..." do robots.txt, do mesmo site.
  def sitemaps_do_robots
    linhas = @busca.arquivo(origem('/robots.txt')).to_s.each_line.map(&:strip)
    sitemaps = linhas.select { |linha| linha.downcase.start_with?(SITEMAP_NO_ROBOTS) }
                     .filter_map { |linha| ENDERECOS.normalizar(linha[SITEMAP_NO_ROBOTS.length..].strip) }
    sitemaps.select { |sitemap| ENDERECOS.site(sitemap) == ENDERECOS.site(@raiz) }.first(SITEMAPS_DO_INDICE)
  end

  def origem(caminho)
    URI.join(@raiz, caminho).to_s
  end
end
