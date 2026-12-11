require 'csv'

# #1431 (PR 2b #3536) — csv: a planilha em texto. O separador é o de SEPARADORES que põe mais registros do começo em
# tabela (linhas seguidas com o mesmo número de colunas), e o texto vem em UTF-8 mesmo quando o arquivo foi salvo no Windows
# (TextoEmUtf8). O texto devolvido tem uma linha por linha do arquivo, com as células separadas por " | ", como o do XLSX;
# com a flag rag_corte_formatos, os blocos são os da planilha (PlanilhaBlocos), sob o nome do documento.
class Autonomia::Agents::Knowledge::Processors::Csv < Autonomia::Agents::Knowledge::Processors::Base
  include Autonomia::Agents::Knowledge::Processors::TextoEmUtf8
  include Autonomia::Agents::Knowledge::Processors::PlanilhaBlocos

  # A vírgula por último: no Brasil ela é a vírgula decimal ("45,00") e divide em duas toda linha que tem preço, também
  # no arquivo separado por ponto e vírgula do Excel em português.
  SEPARADORES = ["\t", ';', '|', ','].freeze
  # Registros lidos para escolher o separador.
  AMOSTRA = 200
  VIRGULA = ','.freeze
  MARCA_DE_ORDEM = "\uFEFF".freeze
  FIM_DE_LINHA_DO_WINDOWS = "\r\n".freeze
  FIM_DE_LINHA = "\n".freeze

  def extract
    linhas = linhas_do_arquivo
    texto = linhas.filter_map { |_, celulas| celulas.compact_blank.join(ENTRE_CELULAS).presence }.join("\n")
    # #3540 — o texto para em MAX_CARACTERES; cortado, os blocos (da planilha inteira) passariam do teto, e o corte vai pelo
    # texto lido.
    lido = no_teto_de_caracteres(texto)
    entregar_blocos(referencia: texto) { blocos_da_planilha([[nil, linhas]]) } if lido.equal?(texto)
    lido
  end

  private

  # [[número da linha no arquivo, [texto de cada célula]], ...]. A célula entre aspas pode ocupar várias linhas do
  # arquivo: o número é o da primeira, como o editor de texto mostra.
  def linhas_do_arquivo
    # O fim de linha do Windows vira o comum: o arquivo que mistura os dois (linhas coladas de outro lugar) não quebra.
    texto = utf8(download_bytes.to_s).delete_prefix(MARCA_DE_ORDEM).gsub(FIM_DE_LINHA_DO_WINDOWS, FIM_DE_LINHA)
    csv = leitor(texto, separador(texto))
    lidas = 0
    csv.map do |celulas|
      primeira = lidas + 1
      lidas += csv.line.count("\n")
      [primeira, celulas.map { |celula| celula.to_s.split.join(' ') }]
    end
  rescue CSV::MalformedCSVError => e
    raise ExtractionError, "csv_parse_failed: #{e.message}"
  end

  def leitor(texto, separador)
    CSV.new(texto, col_sep: separador, liberal_parsing: true)
  end

  # O que põe mais registros em tabela: ao lado de outro com o mesmo número de colunas, mais de uma. A vírgula do texto
  # corrido e a vírgula decimal dividem as linhas cada uma de um jeito; o separador de verdade divide a tabela inteira
  # igual. Primeiro na leitura estrita, em que o separador que quebra as aspas (o ";" dentro das aspas de um CSV de
  # vírgulas) não conta; só se nenhum formar tabela, na tolerante. No empate, o primeiro de SEPARADORES. Sem tabela (o
  # arquivo de um registro só, "Ouro;90,50"), o que divide o primeiro registro em mais células, com o mesmo desempate; se
  # nenhum divide, a vírgula.
  def separador(texto)
    [false, true].each do |tolerante|
      pontos = SEPARADORES.map { |separador| em_tabela(texto, separador, tolerante) }
      return SEPARADORES[pontos.index(pontos.max)] if pontos.max.positive?
    end
    celulas = SEPARADORES.map { |separador| celulas_do_primeiro(texto, separador) }
    celulas.max > 1 ? SEPARADORES[celulas.index(celulas.max)] : VIRGULA
  end

  def celulas_do_primeiro(texto, separador)
    leitor(texto, separador).lazy.reject { |celulas| celulas.compact_blank.empty? }.first.to_a.size
  rescue CSV::MalformedCSVError
    0
  end

  # Quantos dos primeiros AMOSTRA registros com valor ficam em tabela com esse separador. Cada registro inteiro: a célula
  # entre aspas de várias linhas não corta a amostra.
  def em_tabela(texto, separador, tolerante)
    colunas = CSV.new(texto, col_sep: separador, liberal_parsing: tolerante).lazy
                 .reject { |celulas| celulas.compact_blank.empty? }.first(AMOSTRA).map(&:size)
    colunas.each_index.count { |indice| colunas[indice] > 1 && vizinhas(colunas, indice).include?(colunas[indice]) }
  rescue CSV::MalformedCSVError
    0
  end

  def vizinhas(colunas, indice)
    [indice.positive? ? colunas[indice - 1] : nil, colunas[indice + 1]]
  end
end
