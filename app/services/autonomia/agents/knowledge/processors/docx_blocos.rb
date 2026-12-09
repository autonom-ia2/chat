# #1431 (F1, PR 2a #3536) — os blocos do DOCX para o corte por seção, pela estrutura que o próprio Word grava:
# - título: pelo nível de tópico (`w:outlineLvl`) do parágrafo ou do estilo dele, que é o que monta o sumário do Word em
#   qualquer idioma (o Word em português grava o estilo como "Ttulo1"); sem o styles.xml, pelos estilos internos
#   "Title" (nível 0) e "HeadingN" (nível N). O estilo "Título" do documento vale 0, acima do "Título 1";
# - lista: o parágrafo numerado (`w:numPr`, no parágrafo ou no estilo); parágrafos seguidos da lista viram um parágrafo
#   só, com um item por entrada;
# - tabela: a linha marcada como cabeçalho (`w:tblHeader`) ou a primeira dá o título de cada coluna; a célula mesclada no
#   cabeçalho (`w:gridSpan`) dá o título às colunas embaixo dela;
# - texto: `w:tab` vira espaço e `w:br` vira quebra de linha; o conteúdo alternativo (`mc:Fallback`, a cópia da caixa de
#   texto para leitor antigo) fica fora, para não sair duas vezes.
# Nada aqui lê o texto da pessoa.
module Autonomia::Agents::Knowledge::Processors::DocxBlocos
  include Autonomia::Agents::Knowledge::Processors::Blocos

  STYLES_PATH = 'word/styles.xml'.freeze
  NS_BLOCOS = { 'w' => 'http://schemas.openxmlformats.org/wordprocessingml/2006/main',
                'mc' => 'http://schemas.openxmlformats.org/markup-compatibility/2006' }.freeze
  # `w:outlineLvl` vai de 0 (nível 1) a 8; 9 é texto do corpo.
  NIVEL_DO_CORPO = 9
  ESTILO_TITULO_DO_DOCUMENTO = 'title'.freeze
  ESTILO_TITULO = 'heading'.freeze
  ID_TITULO_DO_DOCUMENTO = 'Title'.freeze
  ID_TITULO = 'Heading'.freeze
  # Os pedaços de texto do parágrafo, na ordem: texto, tabulação (fora da definição de paradas, em `w:pPr`) e quebra.
  PEDACOS = './/*[(self::w:t or self::w:tab or self::w:br or self::w:cr) and not(ancestor::mc:Fallback) and ' \
            'not(ancestor::w:pPr)]'.freeze
  ENVOLTORIOS = %w[sdt sdtContent customXml].freeze

  private

  def blocos_do_docx(doc, estilos_xml)
    @estilos = estilos_do(estilos_xml)
    corpo = doc.at_xpath('/w:document/w:body', NS_BLOCOS)
    return [] if corpo.nil?

    @lista_aberta = []
    blocos = elementos(corpo).each_with_object([]) { |nodo, lista| acrescentar_elemento(lista, nodo) }
    fechar_lista(blocos)
    blocos
  end

  # Os parágrafos e as tabelas do corpo, na ordem; o controle de conteúdo (`w:sdt`) e o XML próprio só os embrulham.
  def elementos(nodo)
    nodo.element_children.flat_map do |filho|
      next elementos(filho) if ENVOLTORIOS.include?(filho.name)

      %w[p tbl].include?(filho.name) ? [filho] : []
    end
  end

  def acrescentar_elemento(blocos, nodo)
    return acrescentar_tabela(blocos, nodo) if nodo.name == 'tbl'

    texto = texto_do(nodo)
    return if texto.empty?

    nivel = nivel_do(nodo)
    return @lista_aberta << texto if nivel.nil? && lista?(nodo)

    fechar_lista(blocos)
    blocos << (nivel ? bloco_de_titulo(nivel, texto) : bloco_de_paragrafo(texto))
  end

  def fechar_lista(blocos)
    acrescentar_lista(blocos, @lista_aberta)
    @lista_aberta = []
  end

  def texto_do(nodo)
    nodo.xpath(PEDACOS, NS_BLOCOS).map do |pedaco|
      case pedaco.name
      when 't' then pedaco.text
      when 'tab' then ' '
      else "\n"
      end
    end.join.strip
  end

  def nivel_do(paragrafo)
    proprio = nivel_de_topico(paragrafo.at_xpath('./w:pPr/w:outlineLvl/@w:val', NS_BLOCOS))
    return proprio if proprio

    id = paragrafo.at_xpath('./w:pPr/w:pStyle/@w:val', NS_BLOCOS)&.value
    return if id.nil?

    @estilos.key?(id) ? @estilos[id][:nivel] : nivel_pelo_id(id)
  end

  def lista?(paragrafo)
    numero = paragrafo.at_xpath('./w:pPr/w:numPr/w:numId/@w:val', NS_BLOCOS)&.value
    return numero != '0' if numero

    id = paragrafo.at_xpath('./w:pPr/w:pStyle/@w:val', NS_BLOCOS)&.value
    @estilos.dig(id, :lista) == true
  end

  def nivel_de_topico(valor)
    nivel = Integer(valor.to_s, 10, exception: false)
    nivel + 1 if nivel && nivel < NIVEL_DO_CORPO
  end

  def nivel_pelo_id(id)
    return 0 if id == ID_TITULO_DO_DOCUMENTO
    return unless id.start_with?(ID_TITULO)

    Integer(id.delete_prefix(ID_TITULO), 10, exception: false)
  end

  # { id => { nivel:, lista: } } dos estilos de parágrafo, com o que cada um herda do estilo-base (`w:basedOn`).
  def estilos_do(xml)
    return {} if xml.nil?

    proprios = Nokogiri::XML(xml).xpath('//w:style[@w:type="paragraph"]', NS_BLOCOS).to_h do |estilo|
      [estilo.at_xpath('./@w:styleId', NS_BLOCOS)&.value, proprio_do_estilo(estilo)]
    end
    proprios.transform_values { |estilo| herdado(estilo, proprios) }
  end

  def proprio_do_estilo(estilo)
    nome = estilo.at_xpath('./w:name/@w:val', NS_BLOCOS)&.value.to_s.downcase
    { nome: nome, base: estilo.at_xpath('./w:basedOn/@w:val', NS_BLOCOS)&.value,
      nivel: nivel_de_topico(estilo.at_xpath('./w:pPr/w:outlineLvl/@w:val', NS_BLOCOS)),
      lista: estilo.at_xpath('./w:pPr/w:numPr/w:numId', NS_BLOCOS).present? || nil }
  end

  # O nível e a lista do estilo, ou do primeiro estilo-base que os define (até 10 degraus: o Word não faz cadeia maior).
  def herdado(estilo, todos)
    cadeia = [estilo]
    cadeia << todos[cadeia.last[:base]] while cadeia.size < 10 && cadeia.last[:base] && todos[cadeia.last[:base]]
    { nivel: nivel_pelo_nome(estilo[:nome]) || cadeia.filter_map { |degrau| degrau[:nivel] }.first,
      lista: cadeia.any? { |degrau| degrau[:lista] } }
  end

  # O estilo "Title" do documento fica acima do "heading 1"; o "heading N" sem nível de tópico gravado vale N.
  def nivel_pelo_nome(nome)
    return 0 if nome == ESTILO_TITULO_DO_DOCUMENTO

    Integer(nome.delete_prefix(ESTILO_TITULO).strip, 10, exception: false) if nome.start_with?("#{ESTILO_TITULO} ")
  end

  def acrescentar_tabela(blocos, tabela)
    fechar_lista(blocos)
    fileiras = tabela.xpath('./w:tr', NS_BLOCOS).to_a
    return if fileiras.empty?

    de_cabecalho = [fileiras.take_while { |fileira| fileira.at_xpath('./w:trPr/w:tblHeader', NS_BLOCOS) }.size, 1].max
    cabecalho = titulos_das_colunas(fileiras.first(de_cabecalho))
    bloco = bloco_de_tabela(cabecalho, fileiras.drop(de_cabecalho).map { |fileira| celulas_da_fileira(fileira) })
    # A tabela de uma linha só (a moldura que o Word usa para diagramar) é texto: um parágrafo com as células.
    bloco ||= cabecalho.compact_blank.uniq.join(ENTRE_CELULAS).presence&.then { |texto| bloco_de_paragrafo(texto) }
    blocos << bloco if bloco
  end

  # O título de cada coluna da grade: a célula mesclada (`w:gridSpan`) cobre as colunas embaixo dela; duas linhas de
  # cabeçalho se juntam por coluna.
  def titulos_das_colunas(fileiras)
    grades = fileiras.map { |fileira| celulas_da_fileira(fileira, repetir_mescladas: true) }
    (0...grades.map(&:size).max.to_i).map { |coluna| grades.filter_map { |grade| grade[coluna].presence }.uniq.join(' ') }
  end

  # O texto de cada coluna da grade. Na fileira de dados, a célula mesclada fica na primeira coluna que ela cobre.
  def celulas_da_fileira(fileira, repetir_mescladas: false)
    fileira.xpath('./w:tc', NS_BLOCOS).flat_map do |celula|
      texto = celula.xpath('.//w:p', NS_BLOCOS).map { |paragrafo| texto_do(paragrafo) }.compact_blank.join(' ')
      largura = [Integer(celula.at_xpath('./w:tcPr/w:gridSpan/@w:val', NS_BLOCOS)&.value.to_s, 10, exception: false) || 1, 1].max
      repetir_mescladas ? Array.new(largura, texto) : [texto, *Array.new(largura - 1, '')]
    end
  end
end
