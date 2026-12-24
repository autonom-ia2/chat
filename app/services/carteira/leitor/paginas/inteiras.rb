# O texto de todas as páginas do PDF (#4184), sem escolher nenhuma, para o agente procurar nele depois (Carteira::TextoDoPdf). É parte
# de Carteira::Leitor::Paginas: usa as páginas, o OCR e a conferência de folha escaneada dela.
module Carteira::Leitor::Paginas::Inteiras
  # O OCR leva de 1 a 2 segundos por página: até aqui cabe na trava da leitura (Carteira::LerCoberturasJob::TRAVA).
  MAXIMO_NO_OCR = Autonomia::Agents::Knowledge::Processors::PdfOcr::MAX_PAGINAS_OCR

  # no_turno: quantas folhas escaneadas o cliente espera ler, e quantas páginas ao todo; nil no job. -> { 'paginas' => [{ 'numero',
  # 'texto' }], 'inteiro' => true, 'ocr_falhou' => false }, ou nil quando não cabe no turno. `inteiro`: nenhuma página ficou sem ler.
  # Levanta Ilegivel.
  def inteiras(no_turno: nil)
    abrir if @paginas.nil?
    limite = no_turno || { paginas: Float::INFINITY, escaneadas: Float::INFINITY }
    return if @total > limite[:paginas]

    indices = (0...@total).first(Carteira::Leitor::Paginas::TETO_DE_BUSCA)
    escaneadas = indices.select { |indice| escaneada?(indice) }
    lidas_no_ocr(indices, escaneadas) if escaneadas.size <= limite[:escaneadas]
  end

  private

  def lidas_no_ocr(indices, escaneadas)
    do_ocr = escaneadas.first(MAXIMO_NO_OCR).index_with { |indice| ocr(indice) }
    { 'paginas' => indices.filter_map { |indice| inteira(indice, do_ocr[indice]) },
      'inteiro' => @total == indices.size && do_ocr.size == escaneadas.size && do_ocr.values.all? { |lido| lida_no_ocr?(lido) },
      'ocr_falhou' => ocr_falhou? }
  end

  # A folha em que o OCR não acha nada foi vista; a que ele não leu, ou de que só tirou um pedaço de texto, não.
  def lida_no_ocr?(lido) = lido && (lido.strip.empty? || !sem_texto?(lido))

  # Sem os espaços com que o leitor de PDF imita as colunas: ocupam lugar na pergunta à IA e não dizem nada.
  def inteira(indice, do_ocr)
    linhas = [texto(indice), do_ocr].compact.flat_map(&:lines).map(&:squish)
    texto = linhas.reject(&:empty?).join("\n")
    { 'numero' => indice + 1, 'texto' => texto } if texto.present?
  end
end
