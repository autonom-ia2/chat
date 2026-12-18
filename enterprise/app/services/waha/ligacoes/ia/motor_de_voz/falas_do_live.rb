# As falas inteiras do Live, transcritas, para a Ponte gravar (`[:fala, lado, texto, id, tempo]`). Fora do Live só pelo tamanho.
module Waha::Ligacoes::Ia::MotorDeVoz::FalasDoLive
  # Quanto antes do fim da voz dela o cliente ainda pode estar falando para contar como corte.
  MARGEM_DO_CORTE_MS = 300

  private

  # Cada fala vai com o fim dela no relógio da entrada (`fim_ms`, o áudio do cliente mandado ao Live, o mesmo do `end_ms` das
  # transcrições dele): a transcrição chega fora de ordem, e a emissão vê por ele se o cliente respondeu depois da pergunta (#3988).
  # Da agente, o fim é a entrada no último pedaço com voz; vai também o id dos pedaços dela (`falou`), com que a Ponte sabe quando ela
  # começou (EventosDaVoz#fala), e se o cliente falou por cima (`cortada`): no Live quem para é o modelo, e a fala não é ouvida inteira.
  def fala_do_cliente
    fim = @fim_do_cliente
    @fim_do_cliente = nil
    fala_inteira('cliente', @do_cliente, nil, ({ fim_ms: fim } if fim))
  end

  def fala_da_agente
    voz = @entrada_da_voz.to_i
    cortada = Array(@por_cima).any? { |inicio, fim| corta?(inicio, fim, voz) }
    @por_cima = []
    eventos = fala_inteira('agente', @da_agente, @fala.id, { fim_ms: voz, cortada: (true if cortada) }.compact)
    @ultima_da_agente = { id: @fala.id, fim: voz } if eventos.any?
    eventos
  end

  # Todo áudio mandado ao Live anda o relógio da entrada, também o silêncio enquanto a ligação toca (`manter_a_entrada`).
  def contar_a_entrada(pcm)
    @entrada_ms = @entrada_ms.to_i + Waha::Ligacoes::Ia::Audio.ms(pcm.bytesize)
  end

  def marcar_a_voz(pcm)
    @entrada_da_voz = @entrada_ms.to_i if pcm && @fala.quieto_ms.zero?
  end

  # Cortada é a fala dela em que o cliente ainda falava quando a voz parou, no mesmo relógio (`start_ms` antes do fim da voz, `end_ms`
  # até MARGEM_DO_CORTE_MS antes dele, ou depois). O "uhum" no meio, com ela seguindo, não corta; a resposta dita depois de ela calar
  # também não. O pedaço que chega com a fala em curso é medido no fim dela; o que chega depois de ela gravada, contra a última, que
  # a Ponte marca (`:cortou`).
  def cliente_por_cima(evento)
    inicio = evento['start_ms']
    fim = evento['end_ms']
    return [] unless inicio.is_a?(Numeric) && fim.is_a?(Numeric)

    (@por_cima ||= []) << [inicio, fim] if @fala.falando?
    ultima = @ultima_da_agente
    return [] unless ultima && corta?(inicio, fim, ultima[:fim])

    @ultima_da_agente = nil
    [[:cortou, ultima[:id]]]
  end

  def corta?(inicio, fim, voz)
    inicio < voz && fim >= voz - MARGEM_DO_CORTE_MS
  end

  def fala_inteira(lado, texto, id, tempo)
    return [] if texto.blank?

    dita = texto.squish
    texto.clear
    evento = [:fala, lado, dita, id, tempo]
    evento.pop while evento.last.nil?
    [evento]
  end
end
