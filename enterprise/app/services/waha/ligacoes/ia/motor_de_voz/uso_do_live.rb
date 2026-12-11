# O uso da sessão do GPT-Live (#3659): o Live cobra por segundo de sessão aberta, inclusive enquanto só escuta. Ele
# avisa o total de tempos em tempos (`session.usage.updated`, a cada ~15 s) e ao fechar (`session.closed`); só o que
# ainda não foi cobrado vira `custo`. O que passou desde o último aviso, quando é a Ponte que fecha, é contado pelo
# relógio daqui.
class Waha::Ligacoes::Ia::MotorDeVoz::UsoDoLive
  MODELO = Autonomia::Agents::Voz::SessaoLive::MODELO

  def initialize(relogio)
    @relogio = relogio
    @cobrado = 0.0
  end

  def comecou
    @inicio = @relogio.call
  end

  # `total`: os segundos da sessão até ali, como o Live avisa.
  def avisou(total)
    novo = total.to_f - @cobrado
    return [] unless novo.positive?

    @cobrado = total.to_f
    [[:custo, MODELO, { 'seconds' => novo.round(3) }]]
  end

  # O Live fechou a sessão e mandou o total: nada mais a cobrar depois.
  def fechou(total)
    @fechada = true
    avisou(total)
  end

  # A Ponte fecha a sessão: o resto, pelo relógio.
  def resto
    return [] if @inicio.nil? || @fechada

    @fechada = true
    avisou(@relogio.call - @inicio)
  end
end
