# #3540 — o XML lido em fluxo (Docx) passa por aqui. Conta os bytes já lidos e devolve fim de arquivo em dois casos:
# além do teto do documento inteiro, contra o zip-bomb sem texto, que seria percorrido para sempre; e além do que uma
# unidade sozinha (um parágrafo ou uma tabela, que entram inteiros na memória) pode ter, contra a tabela gigante; este conta
# só entre `nova_unidade!` e `fim_da_unidade!` (o que fica entre as unidades passa em fluxo, sem árvore). O leitor
# do Nokogiri vê o XML cortado e levanta SyntaxError; quem lê confere `parou` e trata como lido em parte.
class Autonomia::Agents::Knowledge::Processors::LeituraLimitada
  # O máximo por leitura: o limite da unidade é conferido a cada pedaço.
  PEDACO = 64 * 1024

  attr_reader :parou

  def initialize(io, total:, por_unidade:)
    @io = io
    @total = total
    @por_unidade = por_unidade
    @lido = 0
    @marco = nil
    @parou = nil
  end

  # Começou uma unidade: o limite dela conta daqui.
  def nova_unidade!
    @marco = @lido
  end

  def fim_da_unidade!
    @marco = nil
  end

  def read(tamanho = nil, _buffer = nil)
    @parou ||= parada
    return if @parou

    pedaco = @io.read([tamanho || PEDACO, PEDACO, @total - @lido].min)
    @lido += pedaco.bytesize if pedaco
    pedaco
  end

  private

  def parada
    return :documento if @lido >= @total

    :unidade if @marco && @lido - @marco >= @por_unidade
  end
end
