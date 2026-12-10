require 'csv'

# #1431 (PR 2b #3536) — csv: a planilha em texto. O separador é o primeiro de SEPARADORES que divide a maior parte das
# primeiras linhas em mais de uma coluna, e o texto vem em UTF-8 mesmo quando o arquivo foi salvo no Windows
# (TextoEmUtf8). O texto devolvido tem uma linha por linha do arquivo, com as células separadas por " | ", como o do XLSX;
# com a flag rag_corte_formatos, os blocos são os da planilha (PlanilhaBlocos), sob o nome do documento.
class Autonomia::Agents::Knowledge::Processors::Csv < Autonomia::Agents::Knowledge::Processors::Base
  include Autonomia::Agents::Knowledge::Processors::TextoEmUtf8
  include Autonomia::Agents::Knowledge::Processors::PlanilhaBlocos

  # A vírgula por último: no Brasil ela é a vírgula decimal ("45,00") e divide em duas toda linha que tem preço, também
  # no arquivo separado por ponto e vírgula do Excel em português.
  SEPARADORES = ["\t", ';', '|', ','].freeze
  # Linhas lidas para escolher o separador.
  AMOSTRA = 50
  VIRGULA = ','.freeze
  MARCA_DE_ORDEM = "\uFEFF".freeze

  def extract
    linhas = linhas_do_arquivo
    texto = linhas.filter_map { |_, celulas| celulas.compact_blank.join(ENTRE_CELULAS).presence }.join("\n")
    entregar_blocos(referencia: texto) { blocos_da_planilha([[nil, linhas]]) }
    texto
  end

  private

  # [[número da linha, [texto de cada célula]], ...]
  def linhas_do_arquivo
    texto = utf8(download_bytes.to_s).delete_prefix(MARCA_DE_ORDEM)
    ler(texto, separador(texto)).each_with_index.map do |celulas, indice|
      [indice + 1, celulas.map { |celula| celula.to_s.split.join(' ') }]
    end
  rescue CSV::MalformedCSVError => e
    raise ExtractionError, "csv_parse_failed: #{e.message}"
  end

  def ler(texto, separador)
    CSV.parse(texto, col_sep: separador, liberal_parsing: true)
  end

  # Nenhum divide a maior parte das linhas: a vírgula (cada linha é uma célula só).
  def separador(texto)
    amostra = texto.each_line.reject { |linha| linha.strip.empty? }.first(AMOSTRA).join
    SEPARADORES.find { |separador| divide_a_maioria?(amostra, separador) } || VIRGULA
  end

  def divide_a_maioria?(amostra, separador)
    linhas = ler(amostra, separador)
    linhas.count { |celulas| celulas.size > 1 } * 2 > linhas.size
  rescue CSV::MalformedCSVError
    false
  end
end
