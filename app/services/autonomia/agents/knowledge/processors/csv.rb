require 'csv'

# #1431 (PR 2b #3536) — csv: a planilha em texto. O separador é o de SEPARADORES que divide mais registros do começo em
# mais de uma coluna, e o texto vem em UTF-8 mesmo quando o arquivo foi salvo no Windows
# (TextoEmUtf8). O texto devolvido tem uma linha por linha do arquivo, com as células separadas por " | ", como o do XLSX;
# com a flag rag_corte_formatos, os blocos são os da planilha (PlanilhaBlocos), sob o nome do documento.
class Autonomia::Agents::Knowledge::Processors::Csv < Autonomia::Agents::Knowledge::Processors::Base
  include Autonomia::Agents::Knowledge::Processors::TextoEmUtf8
  include Autonomia::Agents::Knowledge::Processors::PlanilhaBlocos

  # A vírgula por último: no Brasil ela é a vírgula decimal ("45,00") e divide em duas toda linha que tem preço, também
  # no arquivo separado por ponto e vírgula do Excel em português.
  SEPARADORES = ["\t", ';', '|', ','].freeze
  # Registros lidos para escolher o separador.
  AMOSTRA = 50
  METADE = 0.5
  VIRGULA = ','.freeze
  MARCA_DE_ORDEM = "\uFEFF".freeze
  FIM_DE_LINHA_DO_WINDOWS = "\r\n".freeze
  FIM_DE_LINHA = "\n".freeze

  def extract
    linhas = linhas_do_arquivo
    texto = linhas.filter_map { |_, celulas| celulas.compact_blank.join(ENTRE_CELULAS).presence }.join("\n")
    entregar_blocos(referencia: texto) { blocos_da_planilha([[nil, linhas]]) }
    texto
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

  # O que divide em mais de uma coluna a maior parte dos registros do começo; no empate, o primeiro de SEPARADORES.
  # Nenhum passa da metade: a vírgula (cada linha é uma célula só). O ";" dentro das aspas de um CSV de vírgulas divide
  # só as linhas que o têm, e perde para a vírgula, que divide todas.
  def separador(texto)
    partes = SEPARADORES.map { |separador| parte_dividida(texto, separador) }
    melhor = partes.max
    melhor > METADE ? SEPARADORES[partes.index(melhor)] : VIRGULA
  end

  # A parte dos primeiros AMOSTRA registros com valor que o separador divide. Cada registro inteiro: a célula entre aspas
  # de várias linhas não corta a amostra.
  def parte_dividida(texto, separador)
    registros = leitor(texto, separador).lazy.reject { |celulas| celulas.compact_blank.empty? }.first(AMOSTRA)
    registros.count { |celulas| celulas.size > 1 }.fdiv([registros.size, 1].max)
  rescue CSV::MalformedCSVError
    0
  end
end
