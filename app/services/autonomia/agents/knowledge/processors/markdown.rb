# #1431 (F1, PR 2a #3536) — o Markdown da base. O texto devolvido é o do Text (a marcação tirada, como antes); com a flag
# rag_corte_por_estrutura, os blocos saem da árvore do próprio Markdown (commonmarker), não do texto:
# - título (`#`) com o nível;
# - parágrafo com o texto como escrito: o `_` de `primeira_consulta` e do e-mail fica, a ênfase sai, o link fica com o
#   endereço ("Agende aqui (https://…)");
# - lista com um item por entrada, a lista dentro da lista na sequência; o parágrafo que abre a lista entra como primeiro
#   item (Blocos#acrescentar_lista);
# - tabela com o cabeçalho de cada coluna;
# - citação e bloco de código como parágrafo; HTML solto, pelo texto dele.
class Autonomia::Agents::Knowledge::Processors::Markdown < Autonomia::Agents::Knowledge::Processors::Text
  include Autonomia::Agents::Knowledge::Processors::Blocos

  EXTENSOES = %i[table strikethrough autolink].freeze
  MAILTO = 'mailto:'.freeze

  private

  # O Text decodifica os bytes e chama este método só no material md: os blocos saem do mesmo texto decodificado (o que o
  # Text fizer com a codificação vale aqui também), e o texto devolvido segue o de antes.
  def strip_markdown(texto)
    entregar_blocos { blocos_do_markdown(texto) }
    super
  end

  def blocos_do_markdown(texto)
    CommonMarker.render_doc(texto, :DEFAULT, EXTENSOES).each_with_object([]) { |nodo, blocos| acrescentar_no(blocos, nodo) }
  end

  def acrescentar_no(blocos, nodo)
    case nodo.type
    when :header then acrescentar_texto(blocos, inline(nodo)) { |texto| bloco_de_titulo(nodo.header_level, texto) }
    when :list then acrescentar_lista(blocos, itens_da_lista(nodo))
    when :table then acrescentar_tabela(blocos, nodo)
    when :blockquote then nodo.each { |filho| acrescentar_no(blocos, filho) }
    else acrescentar_texto(blocos, texto_do_bloco(nodo)) { |texto| bloco_de_paragrafo(texto) }
    end
  end

  def acrescentar_texto(blocos, texto)
    texto = texto.to_s.strip
    blocos << yield(texto) if texto.present?
  end

  def acrescentar_tabela(blocos, tabela)
    cabecalho, *fileiras = tabela.map { |fileira| fileira.map { |celula| inline(celula).strip } }
    bloco = bloco_de_tabela(cabecalho.to_a, fileiras)
    blocos << bloco if bloco
  end

  # Cada entrada é um item; a lista dentro dela vem logo depois, também item por item.
  def itens_da_lista(lista)
    lista.flat_map do |entrada|
      filhos = entrada.to_a
      proprio = filhos.reject { |filho| filho.type == :list }.map { |filho| texto_do_bloco(filho).strip }.compact_blank.join(' ')
      [proprio.presence, *filhos.select { |filho| filho.type == :list }.flat_map { |filho| itens_da_lista(filho) }].compact
    end
  end

  def texto_do_bloco(nodo)
    case nodo.type
    when :code_block then nodo.string_content
    when :html then Nokogiri::HTML.fragment(nodo.string_content).xpath('.//text()').map { |pedaco| pedaco.text.strip }.compact_blank.join(' ')
    when :thematic_break then ''
    else inline(nodo)
    end
  end

  def inline(nodo)
    nodo.map do |filho|
      case filho.type
      when :text, :code then filho.string_content
      when :softbreak then ' '
      when :linebreak then "\n"
      when :link then texto_do_link(filho)
      when :html_inline then ''
      else inline(filho)
      end
    end.join
  end

  # O endereço fica junto do texto do link, salvo quando é o próprio texto (o endereço solto, o e-mail).
  def texto_do_link(link)
    rotulo = inline(link)
    endereco = link.url.to_s
    return rotulo if endereco.empty? || [rotulo, "#{MAILTO}#{rotulo}"].include?(endereco)

    rotulo.strip.empty? ? endereco : "#{rotulo} (#{endereco})"
  end
end
