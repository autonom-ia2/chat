# #3618 (PR 2c, #3536) — a página do site lida pela árvore do HTML, para o corte por seção (Knowledge::CortePorSecao),
# como os outros formatos (Blocos). Antes ela ia ao Chunker pelo texto, que adivinhava a estrutura: num site de marketing,
# os títulos e chamadas terminam em "?", o Chunker escolhia o perfil de perguntas frequentes e punha o título da seção na
# frente de cada pedaço (125 de 137 trechos começavam por uma linha repetida, num site real em produção).
#
# - h1–h6: título com o nível;
# - p, div, section e os outros blocos: parágrafo (o texto solto dentro de um bloco também, até o próximo bloco);
# - ul/ol: lista, um item por <li>, a lista de dentro em seguida; o parágrafo que abre a lista entra como primeiro item;
# - table: tabela com o cabeçalho de cada coluna (a primeira linha, quando é toda de <th> ou está no <thead>); a tabela
#   usada como esqueleto da página (célula com título, lista ou outra tabela dentro) é lida como blocos comuns;
# - pre: parágrafo com as quebras de linha da página;
# - <br> (que o Link já trocou por quebra de linha): quebra de linha no parágrafo.
# Menu, cabeçalho, rodapé, script e estilo já saíram antes (Link::NON_CONTENT). A árvore é percorrida até
# PROFUNDIDADE_MAXIMA níveis; dali para baixo, o nó vira o texto dele, sem recursão em Ruby.
module Autonomia::Agents::Knowledge::Processors::SiteBlocos
  include Autonomia::Agents::Knowledge::Processors::Blocos

  TITULOS = { 'h1' => 1, 'h2' => 2, 'h3' => 3, 'h4' => 4, 'h5' => 5, 'h6' => 6 }.freeze
  LISTAS = %w[ul ol].freeze
  # Dentro da célula, um destes faz da tabela um esqueleto de página, não uma tabela de dados.
  ESQUELETO = './/h1|.//h2|.//h3|.//h4|.//h5|.//h6|.//ul|.//ol|.//table'.freeze
  PROFUNDIDADE_MAXIMA = 64
  # As tags que viram parágrafo no texto da página (Link#mark_blocks) e bloco aqui.
  BLOCK_TAGS = %w[address article aside blockquote dd details div dl dt figcaption figure form h1 h2 h3 h4 h5 h6
                  hr li main ol p pre section summary table title tr ul].freeze
  # Mais as partes da tabela e do documento, que aqui também fecham o parágrafo.
  BLOCOS = (BLOCK_TAGS + %w[td th tbody thead tfoot caption body html head]).to_set.freeze

  private

  def blocos_do_site(doc)
    blocos = []
    linha = []
    percorrer(doc.root, blocos, linha, 1)
    fechar_paragrafo(blocos, linha)
    blocos
  end

  def percorrer(nodo, blocos, linha, profundidade)
    return linha << nodo.text if profundidade > PROFUNDIDADE_MAXIMA

    nodo.children.each do |filho|
      next linha << filho.content if filho.text?
      next unless filho.element?

      ler_elemento(filho, blocos, linha, profundidade)
    end
  end

  def ler_elemento(elemento, blocos, linha, profundidade)
    nome = elemento.name
    return percorrer(elemento, blocos, linha, profundidade + 1) unless bloco?(nome)

    fechar_paragrafo(blocos, linha)
    if TITULOS.key?(nome) then acrescentar_titulo(blocos, elemento)
    elsif LISTAS.include?(nome) then acrescentar_lista(blocos, itens_do_site(elemento, profundidade))
    elsif nome == 'table' && !esqueleto?(elemento) then acrescentar_tabela_do_site(blocos, elemento)
    elsif nome == 'pre' then acrescentar_pre(blocos, elemento)
    else
      percorrer(elemento, blocos, linha, profundidade + 1)
      fechar_paragrafo(blocos, linha)
    end
  end

  def bloco?(nome)
    BLOCOS.include?(nome)
  end

  def acrescentar_titulo(blocos, elemento)
    texto = em_uma_linha(elemento.text)
    blocos << bloco_de_titulo(TITULOS.fetch(elemento.name), texto) if texto.present?
  end

  def acrescentar_pre(blocos, elemento)
    texto = elemento.text.strip
    blocos << bloco_de_paragrafo(texto) if texto.present?
  end

  # O texto acumulado vira um parágrafo, com as quebras dos <br>, e a linha recomeça vazia.
  def fechar_paragrafo(blocos, linha)
    texto = linha.join.split("\n").map { |pedaco| em_uma_linha(pedaco) }.compact_blank.join("\n")
    linha.clear
    blocos << bloco_de_paragrafo(texto) if texto.present?
  end

  # Cada <li> é um item; a lista dentro dele vem logo depois, também item por item. O que está na lista fora de um <li>
  # (o link ou o bloco que o construtor de site pôs direto no <ul>) também é item: nada da lista some.
  def itens_do_site(lista, profundidade)
    return [em_uma_linha(lista.text)].compact_blank if profundidade > PROFUNDIDADE_MAXIMA

    lista.children.flat_map do |item|
      next [] unless item.element? || item.text?

      item.name == 'li' ? itens_do_li(item, profundidade) : [em_uma_linha(item.text)].compact_blank
    end
  end

  def itens_do_li(item, profundidade)
    dentro = item.xpath('./ul|./ol')
    proprio = em_uma_linha(item.children.reject { |filho| dentro.include?(filho) }.map(&:text).join)
    [proprio.presence, *dentro.flat_map { |sublista| itens_do_site(sublista, profundidade + 1) }].compact
  end

  def esqueleto?(tabela)
    tabela.xpath('./tr/*|./*/tr/*').any? { |celula| celula.at_xpath(ESQUELETO) }
  end

  def acrescentar_tabela_do_site(blocos, tabela)
    linhas = tabela.xpath('./tr|./*/tr')
    celulas = linhas.map { |fileira| fileira.xpath('./th|./td').map { |celula| em_uma_linha(celula.text) } }
    acrescentar_legenda(blocos, tabela)
    return if celulas.flatten.compact_blank.empty?

    cabecalho = cabecalho?(linhas.first) ? celulas.shift : []
    bloco = bloco_de_tabela(cabecalho, celulas)
    blocos << bloco if bloco
  end

  # A legenda da tabela ("Valores para clientes antigos") é parágrafo logo antes dela.
  def acrescentar_legenda(blocos, tabela)
    legenda = em_uma_linha(tabela.xpath('./caption').text)
    blocos << bloco_de_paragrafo(legenda) if legenda.present?
  end

  def cabecalho?(fileira)
    celulas = fileira.xpath('./th|./td')
    fileira.parent.name == 'thead' || (celulas.any? && celulas.all? { |celula| celula.name == 'th' })
  end

  def em_uma_linha(texto)
    texto.to_s.split.join(' ')
  end
end
