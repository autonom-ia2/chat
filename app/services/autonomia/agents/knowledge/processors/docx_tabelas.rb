# #1431 (F1, PR 2a #3536) — as tabelas do DOCX para o corte por seção (parte de DocxBlocos, que dá NS_TABELA e texto_do):
# - o cabeçalho são as linhas marcadas para repetir (`w:tblHeader`) ou, sem elas, a primeira em destaque (todo o
#   texto em negrito, ou o estilo da tabela com formato próprio na primeira linha, ligado em `w:tblLook`), como no PDF
#   (PdfTabelas: sem destaque, nenhuma linha vira cabeçalho, para não rotular a tabela de chave e valor com os dados da
#   primeira linha); a célula mesclada no cabeçalho (`w:gridSpan`) dá o título às colunas embaixo dela; a marca desligada
#   (`w:val` 0, false ou off) não conta;
# - a célula mesclada na vertical (`w:vMerge`) repete o valor de cima em cada fileira que cobre: a fileira de baixo é do
#   mesmo plano que a de cima;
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

    bloco = bloco_de_tabela(*cabecalho_e_dados(tabela, fileiras))
    blocos << bloco if bloco
  end

  # [títulos das colunas, fileiras de dados]. Título de coluna longo demais: a tabela fica sem rótulos, com as linhas do
  # cabeçalho como as outras (Blocos).
  def cabecalho_e_dados(tabela, fileiras)
    cabecalhos = fileiras.first(fileiras_de_cabecalho(tabela, fileiras))
    cabecalho = titulos_das_colunas(cabecalhos.map { |fileira| celulas_da_fileira(fileira, repetir_mescladas: true) })
    dados = fileiras.drop(cabecalhos.size).each_with_object([]) { |fileira, grades| grades << celulas_da_fileira(fileira, acima: grades.last) }
    return [[], [*cabecalhos.map { |fileira| celulas_da_fileira(fileira) }, *dados]] if cabecalho.nil?

    [cabecalho, dados]
  end

  def acrescentar_texto_da_fileira(blocos, fileira)
    texto = celulas_da_fileira(fileira).compact_blank.join(ENTRE_CELULAS)
    blocos << bloco_de_paragrafo(texto) if texto.present?
  end

  # As linhas marcadas para repetir no alto de cada página ou, sem elas, a primeira em destaque. Toda linha marcada é
  # tabela sem dados: nenhum cabeçalho.
  def fileiras_de_cabecalho(tabela, fileiras)
    marcadas = fileiras.take_while { |fileira| ligado?(fileira.at_xpath('./w:trPr/w:tblHeader', NS_TABELA)) }.size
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
    trechos.any? && trechos.all? { |trecho| ligado?(trecho.at_xpath('./w:rPr/w:b', NS_TABELA)) }
  end

  # A marca do Word presente e sem `w:val` desligado.
  def ligado?(marca)
    !marca.nil? && DESLIGADO.exclude?(marca.attribute_with_ns('val', NS_TABELA['w'])&.value.to_s)
  end

  # O título de cada coluna da grade: a célula mesclada (`w:gridSpan`) cobre as colunas embaixo dela, com o mesmo texto
  # (a mesma string, sem cópia); duas linhas de cabeçalho se juntam por coluna. Nil quando um título passaria de
  # Blocos::MAXIMO_DO_TITULO_DA_COLUNA: o tamanho é conferido antes de juntar, para a célula enorme mesclada em 63
  # colunas não virar 63 cópias.
  def titulos_das_colunas(grades)
    colunas = (0...grades.map(&:size).max.to_i).map { |coluna| valores_da_coluna(grades, coluna) }
    return if colunas.any? { |valores| titulo_longo?(valores) }

    colunas.map { |valores| valores.one? ? valores.first : valores.join(' ') }
  end

  def valores_da_coluna(grades, coluna)
    grades.filter_map { |grade| grade[coluna].presence }.uniq
  end

  def titulo_longo?(valores)
    valores.sum(&:length) + valores.size - 1 > MAXIMO_DO_TITULO_DA_COLUNA
  end

  # O texto de cada coluna da grade. Na fileira de dados, a célula mesclada fica na primeira coluna que ela cobre; a que
  # continua a mesclagem vertical da fileira de cima (`acima`) e não tem texto próprio fica com o valor dela.
  def celulas_da_fileira(fileira, repetir_mescladas: false, acima: nil)
    filhos(fileira, 'tc').each_with_object([]) do |celula, grade|
      texto = texto_da_celula(celula)
      texto = acima.to_a[grade.size].to_s if texto.empty? && continua_a_de_cima?(celula)
      largura = (Integer(celula.at_xpath('./w:tcPr/w:gridSpan/@w:val', NS_TABELA)&.value.to_s, 10, exception: false) || 1)
                .clamp(1, MAX_COLUNAS)
      grade.concat(repetir_mescladas ? Array.new(largura, texto) : [texto, *Array.new(largura - 1, '')])
    end
  end

  # O parágrafo da caixa de texto dentro de outro parágrafo já sai no texto deste.
  def texto_da_celula(celula)
    celula.xpath('.//w:p[not(ancestor::w:p)]', NS_TABELA).map { |paragrafo| texto_do(paragrafo) }.compact_blank.join(' ')
  end

  # `w:vMerge` sem `w:val` ou com "continue" continua a de cima; "restart" começa uma mesclagem nova.
  def continua_a_de_cima?(celula)
    mesclagem = celula.at_xpath('./w:tcPr/w:vMerge', NS_TABELA)
    !mesclagem.nil? && mesclagem.attribute_with_ns('val', NS_TABELA['w'])&.value.to_s != 'restart'
  end

  # Os filhos com o nome dado, de dentro dos envoltórios também.
  def filhos(pai, nome)
    pai.element_children.flat_map do |filho|
      next filhos(filho, nome) if ENVOLTORIOS_DA_TABELA.include?(filho.name)

      filho.name == nome ? [filho] : []
    end
  end
end
