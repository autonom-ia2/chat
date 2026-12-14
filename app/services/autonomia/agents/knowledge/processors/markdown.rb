# #1431 (F1, PR 2a #3536) — o Markdown da base. O texto devolvido é o do Text (a marcação tirada, como antes); com a flag
# rag_corte_formatos, os blocos saem da árvore do próprio Markdown (commonmarker), não do texto:
# - título (`#`) com o nível;
# - parágrafo com o texto como escrito: o `_` de `primeira_consulta` e do e-mail fica, a ênfase sai, o link fica com o
#   endereço ("Agende aqui (https://…)"), até MAXIMO_DO_ENDERECO: o endereço maior fica fora, como no texto de antes (o
#   mesmo endereço repetido em milhares de links multiplicaria o texto);
# - lista com um item por entrada, a lista dentro da lista na sequência; o parágrafo que abre a lista entra como primeiro
#   item (Blocos#acrescentar_lista);
# - tabela com o cabeçalho de cada coluna; dentro de um item de lista, uma fileira por linha, as células separadas;
# - citação e bloco de código como parágrafo; HTML solto, pelo texto dele.
# A árvore é percorrida até PROFUNDIDADE_MAXIMA níveis (citação dentro de citação, ênfase dentro de ênfase, lista dentro
# de lista); dali para baixo, o nó vira o texto puro que o próprio commonmarker gera, sem recursão em Ruby: o arquivo com
# milhares de `>` não estoura a pilha.
class Autonomia::Agents::Knowledge::Processors::Markdown < Autonomia::Agents::Knowledge::Processors::Text
  include Autonomia::Agents::Knowledge::Processors::Blocos

  EXTENSOES = %i[table strikethrough autolink].freeze
  MAILTO = 'mailto:'.freeze
  PROFUNDIDADE_MAXIMA = 32
  # Largura 0: o texto puro sai sem quebra de linha imposta.
  SEM_QUEBRA = 0
  RECIPIENTES = %i[blockquote list item].freeze
  MAXIMO_DO_ENDERECO = 300
  # O que vira sempre o mesmo texto: a quebra suave é espaço, a forçada é quebra, o HTML no meio da linha sai.
  INLINE_FIXO = { softbreak: ' ', linebreak: "\n", html_inline: '' }.freeze

  private

  # O Text decodifica os bytes e chama este método só no material md: os blocos saem do mesmo texto decodificado (o que o
  # Text fizer com a codificação vale aqui também), e o texto devolvido segue o de antes.
  def strip_markdown(texto)
    lido = super
    entregar_blocos(referencia: lido) { blocos_do_markdown(texto) }
    lido
  end

  def blocos_do_markdown(texto)
    CommonMarker.render_doc(texto, :DEFAULT, EXTENSOES).each_with_object([]) { |nodo, blocos| acrescentar_no(blocos, nodo, 1) }
  end

  def acrescentar_no(blocos, nodo, profundidade)
    return acrescentar_texto(blocos, texto_puro(nodo)) { |texto| bloco_de_paragrafo(texto) } if profundidade > PROFUNDIDADE_MAXIMA

    case nodo.type
    when :header then acrescentar_texto(blocos, inline(nodo, profundidade)) { |texto| bloco_de_titulo(nodo.header_level, texto) }
    when :list then acrescentar_lista(blocos, itens_da_lista(nodo, profundidade))
    when :table then acrescentar_tabela(blocos, nodo, profundidade)
    when :blockquote then nodo.each { |filho| acrescentar_no(blocos, filho, profundidade + 1) }
    else acrescentar_texto(blocos, texto_do_bloco(nodo, profundidade)) { |texto| bloco_de_paragrafo(texto) }
    end
  end

  def acrescentar_texto(blocos, texto)
    texto = texto.to_s.strip
    blocos << yield(texto) if texto.present?
  end

  def acrescentar_tabela(blocos, tabela, profundidade)
    cabecalho, *fileiras = celulas_da_tabela(tabela, profundidade)
    bloco = bloco_de_tabela(cabecalho.to_a, fileiras)
    blocos << bloco if bloco
  end

  def celulas_da_tabela(tabela, profundidade)
    tabela.map { |fileira| fileira.map { |celula| inline(celula, profundidade + 1).strip } }
  end

  # Cada entrada é um item; a lista dentro dela vem logo depois, também item por item.
  def itens_da_lista(lista, profundidade)
    return [texto_puro(lista)].compact_blank if profundidade > PROFUNDIDADE_MAXIMA

    lista.flat_map do |entrada|
      filhos = entrada.to_a
      proprio = filhos.reject { |filho| filho.type == :list }.map { |filho| texto_do_bloco(filho, profundidade + 1).strip }
      dentro = filhos.select { |filho| filho.type == :list }.flat_map { |filho| itens_da_lista(filho, profundidade + 1) }
      [proprio.compact_blank.join(' ').presence, *dentro].compact
    end
  end

  def texto_do_bloco(nodo, profundidade)
    return texto_puro(nodo) if profundidade > PROFUNDIDADE_MAXIMA
    return texto_dos_filhos(nodo, profundidade) if RECIPIENTES.include?(nodo.type)

    case nodo.type
    when :code_block then nodo.string_content
    when :html then texto_do_html(nodo)
    when :thematic_break then ''
    when :table then texto_da_tabela(nodo, profundidade)
    else inline(nodo, profundidade)
    end
  end

  def texto_dos_filhos(nodo, profundidade)
    nodo.map { |filho| texto_do_bloco(filho, profundidade + 1).strip }.compact_blank.join(' ')
  end

  def texto_do_html(nodo)
    Nokogiri::HTML.fragment(nodo.string_content).xpath('.//text()').map { |pedaco| pedaco.text.strip }.compact_blank.join(' ')
  end

  # A tabela dentro de um item de lista: uma fileira por linha, as células separadas.
  def texto_da_tabela(tabela, profundidade)
    celulas_da_tabela(tabela, profundidade).map { |celulas| celulas.compact_blank.join(ENTRE_CELULAS) }.compact_blank.join("\n")
  end

  def inline(nodo, profundidade)
    return texto_puro(nodo) if profundidade > PROFUNDIDADE_MAXIMA

    nodo.map do |filho|
      next INLINE_FIXO[filho.type] if INLINE_FIXO.key?(filho.type)

      case filho.type
      when :text, :code then filho.string_content
      when :link then texto_do_link(filho, profundidade + 1)
      else inline(filho, profundidade + 1)
      end
    end.join
  end

  # O endereço fica junto do texto do link, salvo quando é o próprio texto (o endereço solto, o e-mail) ou passa de
  # MAXIMO_DO_ENDERECO; o link sem texto fica com o endereço. Cada link gasta o orçamento dos blocos.
  def texto_do_link(link, profundidade)
    rotulo = inline(link, profundidade)
    endereco = link.url.to_s
    return gastar!(rotulo.strip.empty? ? endereco : rotulo) if endereco.length > MAXIMO_DO_ENDERECO
    return gastar!(rotulo) if endereco.empty? || [rotulo, "#{MAILTO}#{rotulo}"].include?(endereco)

    gastar!(rotulo.strip.empty? ? endereco : "#{rotulo} (#{endereco})")
  end

  # O texto do nó pelo renderizador do commonmarker (em C, sem recursão em Ruby), para o que passa da profundidade, numa
  # linha só: o recuo de cada nível, que o renderizador repete, não multiplica o tamanho.
  def texto_puro(nodo)
    nodo.to_plaintext(:DEFAULT, SEM_QUEBRA).squish
  end
end
