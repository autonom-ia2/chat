# #3531 — a janela deslizante do Chunker, para unidade única acima do teto: corta o corpo longo em pedaços com
# overlap, quebrando numa fronteira natural perto do fim da janela, e cada pedaço herda o cabeçalho da seção.
# Saiu da classe para ela caber no Metrics/ClassLength quando o conserto do laço entrou.
module Autonomia::Agents::Knowledge::Chunker::Janela
  # Procura uma fronteira natural nesta janela final do chunk (em chars) antes do corte duro.
  BOUNDARY_LOOKBACK = 200
  BOUNDARIES = ["\n\n", '. ', ".\n", '; ', "\n"].freeze

  private

  # A janela encolhe pelo tamanho do título p/ o chunk final (título + pedaço) não estourar @max, mas nunca fica
  # menor que metade do teto: com um título maior que isso (só com `max:` muito baixo) o trecho passa do teto.
  # Cada volta anda pelo menos metade do trecho que emite (título + janela), com a fronteira natural valendo só a
  # partir daí: o total fica perto de 2x o corpo. Antes a janela caía para 20 com cabeçalho longo e o cursor andava
  # 1 caractere por volta (601 trechos num site de 15 mil caracteres).
  def split_long_unit(unit)
    reserve = @heading ? @heading.length + 1 : 0
    window = [@max - reserve, @max / 2, min_chunk].max
    min_step = [(window + reserve + 1) / 2, window].min
    pieces = []
    cursor = 0
    while cursor < unit.length
      stop = boundary_stop(unit, cursor + min_step, [cursor + window, unit.length].min)
      piece = unit[cursor...stop].strip
      pieces << chunk_struct.new(text: inherit_heading(piece), heading: @heading, keyword_source: piece) if piece.length >= min_chunk
      break if stop >= unit.length

      cursor = [stop - @overlap, cursor + min_step].max
    end
    pieces
  end

  # Tenta terminar o chunk numa fronteira natural dentro dos últimos BOUNDARY_LOOKBACK chars, nunca antes de
  # earliest; senão corta no limite duro.
  def boundary_stop(text, earliest, hard_stop)
    return hard_stop if hard_stop >= text.length

    window_start = [hard_stop - BOUNDARY_LOOKBACK, earliest].max
    best = BOUNDARIES.filter_map do |sep|
      idx = text.rindex(sep, hard_stop - 1)
      idx + sep.length if idx && idx >= window_start
    end.max
    best || hard_stop
  end

  def min_chunk
    Autonomia::Agents::Knowledge::Chunker::MIN_CHUNK
  end

  def chunk_struct
    Autonomia::Agents::Knowledge::Chunker::Chunk
  end
end
