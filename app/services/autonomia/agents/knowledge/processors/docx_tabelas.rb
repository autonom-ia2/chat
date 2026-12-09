# #1431 (F1, PR 2a #3536) — as tabelas do DOCX para o corte por seção (parte de DocxBlocos, que dá NS_TABELA e texto_do):
# - o cabeçalho são as linhas marcadas para repetir (`w:tblHeader`) ou, sem elas, a primeira em destaque (todo o
#   texto em negrito, ou o estilo da tabela com formato próprio na primeira linha, ligado em `w:tblLook`), como no PDF
#   (PdfTabelas: sem destaque, nenhuma linha vira cabeçalho, para não rotular a tabela de chave e valor com os dados da
#   primeira linha); a célula mesclada no cabeçalho (`w:gridSpan`) dá o título às colunas embaixo dela;
# - a tabela de uma linha só (a moldura que o Word usa para diagramar) é um parágrafo com as células.
module Autonomia::Agents::Knowledge::Processors::DocxTabelas
  include Autonomia::Agents::Knowledge::Processors::Blocos

  NS_TABELA = { 'w' => 'http://schemas.openxmlformats.org/wordprocessingml/2006/main' }.freeze
  # O Word não passa de 63 colunas; a largura da célula mesclada vem do arquivo e não pode inflar a memória.
  MAX_COLUNAS = 63
  DESLIGADO = %w[0 false off].freeze
  # `w:tblLook w:val` antigo, em hexadecimal: o bit da primeira linha.
  BIT_DA_PRIMEIRA_LINHA = 0x20
  # O controle de conteúdo e o XML próprio também embrulham linhas e células.
  ENVOLTORIOS_DA_TABELA = %w[sdt sdtContent customXml].freeze

  private

  # Os estilos de tabela com formato próprio na primeira linha (`w:tblStylePr w:type="firstRow"`).
  def tabelas_com_cabecalho(estilos)
    return Set.new if estilos.nil?

    estilos.xpath('//w:style[@w:type="table"][w:tblStylePr[@w:type="firstRow"]]/@w:styleId', NS_TABELA).to_set(&:value)
  end

  def acrescentar_tabela(blocos, tabela)
    fechar_lista(blocos)
    fileiras = filhos(tabela, 'tr')
    return if fileiras.empty?
    # A tabela de uma linha só (a moldura que o Word usa para diagramar) é texto: um parágrafo com as células.
    return acrescentar_texto_da_fileira(blocos, fileiras.first) if fileiras.one?

    de_cabecalho = fileiras_de_cabecalho(tabela, fileiras)
    cabecalho = titulos_das_colunas(fileiras.first(de_cabecalho))
    bloco = bloco_de_tabela(cabecalho, fileiras.drop(de_cabecalho).map { |fileira| celulas_da_fileira(fileira) })
    blocos << bloco if bloco
  end

  def acrescentar_texto_da_fileira(blocos, fileira)
    texto = celulas_da_fileira(fileira).compact_blank.join(ENTRE_CELULAS)
    blocos << bloco_de_paragrafo(texto) if texto.present?
  end

  # As linhas marcadas para repetir no alto de cada página ou, sem elas, a primeira em destaque. Toda linha marcada é
  # tabela sem dados: nenhum cabeçalho.
  def fileiras_de_cabecalho(tabela, fileiras)
    marcadas = fileiras.take_while { |fileira| fileira.at_xpath('./w:trPr/w:tblHeader', NS_TABELA) }.size
    return (marcadas < fileiras.size ? marcadas : 0) if marcadas.positive?

    primeira_em_destaque?(tabela, fileiras.first) ? 1 : 0
  end

  def primeira_em_destaque?(tabela, fileira)
    estilo = tabela.at_xpath('./w:tblPr/w:tblStyle/@w:val', NS_TABELA)&.value
    (@tabelas_com_cabecalho.include?(estilo) && primeira_linha_ligada?(tabela)) || em_negrito?(fileira)
  end

  # `w:tblLook`: o atributo `w:firstRow` ou, no formato antigo, o bit da primeira linha em `w:val`.
  def primeira_linha_ligada?(tabela)
    aparencia = tabela.at_xpath('./w:tblPr/w:tblLook', NS_TABELA)
    return false if aparencia.nil?

    primeira = aparencia.attribute_with_ns('firstRow', NS_TABELA['w'])&.value
    return DESLIGADO.exclude?(primeira) if primeira

    aparencia.attribute_with_ns('val', NS_TABELA['w'])&.value.to_s.to_i(16).anybits?(BIT_DA_PRIMEIRA_LINHA)
  end

  # Todo pedaço de texto da linha em negrito (`w:b` ligado no próprio trecho).
  def em_negrito?(fileira)
    trechos = fileira.xpath('.//w:r[w:t[normalize-space()]]', NS_TABELA)
    trechos.any? && trechos.all? do |trecho|
      negrito = trecho.at_xpath('./w:rPr/w:b', NS_TABELA)
      negrito && DESLIGADO.exclude?(negrito.attribute_with_ns('val', NS_TABELA['w'])&.value.to_s)
    end
  end

  # O título de cada coluna da grade: a célula mesclada (`w:gridSpan`) cobre as colunas embaixo dela; duas linhas de
  # cabeçalho se juntam por coluna.
  def titulos_das_colunas(fileiras)
    grades = fileiras.map { |fileira| celulas_da_fileira(fileira, repetir_mescladas: true) }
    (0...grades.map(&:size).max.to_i).map { |coluna| grades.filter_map { |grade| grade[coluna].presence }.uniq.join(' ') }
  end

  # O texto de cada coluna da grade. Na fileira de dados, a célula mesclada fica na primeira coluna que ela cobre.
  def celulas_da_fileira(fileira, repetir_mescladas: false)
    filhos(fileira, 'tc').flat_map do |celula|
      # O parágrafo da caixa de texto dentro de outro parágrafo já sai no texto deste.
      texto = celula.xpath('.//w:p[not(ancestor::w:p)]', NS_TABELA).map { |paragrafo| texto_do(paragrafo) }.compact_blank.join(' ')
      largura = (Integer(celula.at_xpath('./w:tcPr/w:gridSpan/@w:val', NS_TABELA)&.value.to_s, 10, exception: false) || 1)
                .clamp(1, MAX_COLUNAS)
      repetir_mescladas ? Array.new(largura, texto) : [texto, *Array.new(largura - 1, '')]
    end
  end

  # Os filhos com o nome dado, de dentro dos envoltórios também.
  def filhos(pai, nome)
    pai.element_children.flat_map do |filho|
      next filhos(filho, nome) if ENVOLTORIOS_DA_TABELA.include?(filho.name)

      filho.name == nome ? [filho] : []
    end
  end
end
