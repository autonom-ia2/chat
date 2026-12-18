# As falas inteiras do Live, transcritas, para a Ponte gravar (`[:fala, lado, texto, id, tempo]`). Fora do Live só pelo tamanho.
module Waha::Ligacoes::Ia::MotorDeVoz::FalasDoLive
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
    tempo = { fim_ms: @entrada_da_voz.to_i, cortada: (true if @agente_cortada) }.compact
    @agente_cortada = false
    fala_inteira('agente', @da_agente, @fala.id, tempo)
  end

  def marcar_a_voz(pcm)
    @entrada_da_voz = @entrada_ms.to_i if pcm && @fala.quieto_ms.zero?
  end

  def cliente_por_cima
    @agente_cortada = true if @fala.falando?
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
