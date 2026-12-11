# O relógio da sessão do GPT-Live (#3673), para saber o que o cliente disse antes de a agente tomar a vez. A transcrição
# dele traz o intervalo em que cada pedaço foi dito (`end_ms`, em milissegundos desde o início da sessão) e chega de
# 0,5 a 2,4 s depois da fala. O relógio é a própria saída, contínua desde o início: os milissegundos de áudio que já
# chegaram (na prova de 11/12/2026, cada pedaço do cliente chegou com o relógio de 0,3 a 1 s à frente do `end_ms` dele,
# e o `offset_ms` da delegação foi o `end_ms` da fala que a motivou).
#
# A vez da agente começa quando a voz dela aparece (o começo do pedaço) ou quando ela delega (o `offset_ms` que o Live
# manda: o fim da fala do cliente que a fez delegar). O pedaço do cliente que terminou até ali chegou atrasado: ela já o
# tinha ouvido quando decidiu responder.
class Waha::Ligacoes::Ia::MotorDeVoz::TempoDaSessao
  attr_reader :ms

  def initialize
    @ms = 0
    @antes = 0
  end

  # Um pedaço da saída (`session.output_audio.delta`): devolve o PCM e anda o relógio.
  def saida(evento)
    pcm = Base64.decode64(evento['delta'].to_s)
    @antes = @ms
    @ms += Waha::Ligacoes::Ia::Audio.ms(pcm.bytesize)
    pcm
  end

  # A voz da agente apareceu no último pedaço da saída.
  def agente_falou
    vez_da_agente(@antes)
  end

  def agente_delegou(offset_ms)
    vez_da_agente(offset_ms || @ms)
  end

  def atrasada?(fim)
    @vez.present? && fim.is_a?(Numeric) && fim <= @vez
  end

  private

  def vez_da_agente(inicio)
    @vez = [@vez.to_i, inicio.to_i].max
  end
end
