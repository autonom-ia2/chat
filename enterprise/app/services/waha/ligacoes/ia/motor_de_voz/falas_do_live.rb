# As falas inteiras do Live, transcritas, para a Ponte gravar (`[:fala, lado, texto, id, tempo]`). Fora do Live só pelo tamanho.
module Waha::Ligacoes::Ia::MotorDeVoz::FalasDoLive
  private

  # Cada fala vai com o fim dela no relógio da sessão (`fim_ms`): a transcrição chega fora de ordem, e a emissão vê por ele se o
  # cliente respondeu depois da pergunta (#3988). A agente leva também o id dos pedaços dela (`falou`), com que a Ponte sabe quando
  # ela começou (EventosDaVoz#fala).
  def fala_do_cliente
    fim = @fim_do_cliente
    @fim_do_cliente = nil
    fala_inteira('cliente', @do_cliente, nil, fim)
  end

  def fala_da_agente
    fala_inteira('agente', @da_agente, @fala.id, @tempo.ms - @fala.quieto_ms)
  end

  def fala_inteira(lado, texto, id, fim_ms)
    return [] if texto.blank?

    dita = texto.squish
    texto.clear
    evento = [:fala, lado, dita, id, ({ fim_ms: fim_ms } if fim_ms)]
    evento.pop while evento.last.nil?
    [evento]
  end
end
