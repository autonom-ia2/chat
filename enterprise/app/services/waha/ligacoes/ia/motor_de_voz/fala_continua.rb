# Do áudio contínuo do GPT-Live, só a fala (#3659). O Live manda a saída sem parar, em pedaços de 100 ms, com o silêncio
# junto e sem dizer onde uma fala começa ou termina. Aqui cada pedaço é medido pela energia (RMS) e só passa o que é
# fala:
# - a fala começa no primeiro pedaço com voz, e leva na frente o colchão de quem toca: o pedaço anterior (o começo
#   suave da palavra) e, antes dele, silêncio até completar `colchao_ms`. A Saida consome quadros de 60 ms no relógio
#   dela e completa com zeros o quadro que não fecha: sem folga, o pedaço que atrasa vira uma pausa no meio da palavra;
# - as pausas passam junto, até CAUDA_MS sem voz (entre duas frases da mesma fala houve até 1,4 s nas provas de
#   10/12/2026). Passou disso, a fala terminou e o silêncio não passa mais.
class Waha::Ligacoes::Ia::MotorDeVoz::FalaContinua
  Audio = Waha::Ligacoes::Ia::Audio
  # O mesmo limiar das provas: abaixo dele, o pedaço é silêncio.
  LIMIAR = 300
  CAUDA_MS = 1_500
  COLCHAO_MS = 100

  # Quantas falas já começaram: o número da fala em curso (ou da última).
  attr_reader :numero

  def initialize(cauda_ms: CAUDA_MS, colchao_ms: COLCHAO_MS)
    @cauda_ms = cauda_ms
    @colchao = colchao_ms * Audio::MOTOR * 2 / 1000
    @numero = 0
    @parte = 0
    @falando = false
    @quieto = 0
    @anterior = ''.b
  end

  def falando?
    @falando
  end

  # O id da fala, o mesmo nos pedaços e na transcrição dela (#3988). A resposta do backend emendada na fala de antes, sem a pausa
  # que a termina, é outra parte, com outro id: o que veio depois da resposta é dito sabendo dela (`partir`).
  def id
    @parte.zero? ? "live-#{@numero}" : "live-#{@numero}.#{@parte}"
  end

  def partir
    @parte += 1
  end

  # Há quanto tempo, dentro da fala, a voz parou: o fim dela no relógio da sessão é o agora menos isso.
  def quieto_ms
    @quieto
  end

  # Um pedaço da saída, PCM 16 kHz. Devolve [o que tocar (ou nil), :comecou | :terminou | nil].
  def passar(pcm)
    return com_voz(pcm) if voz?(pcm)
    return sem_voz(pcm) if @falando

    @anterior = pcm
    [nil, nil]
  end

  private

  def com_voz(pcm)
    @quieto = 0
    return [pcm, nil] if @falando

    @falando = true
    @numero += 1
    @parte = 0
    inicio = colchao + pcm
    @anterior = ''.b
    [inicio, :comecou]
  end

  def colchao
    ("\x00".b * [@colchao - @anterior.bytesize, 0].max) + @anterior
  end

  def sem_voz(pcm)
    @quieto += Audio.ms(pcm.bytesize)
    return [pcm, nil] if @quieto < @cauda_ms

    @falando = false
    @anterior = pcm
    [nil, :terminou]
  end

  def voz?(pcm)
    amostras = pcm.unpack('s<*')
    amostras.any? && Math.sqrt(amostras.sum { |amostra| amostra * amostra } / amostras.size.to_f) > LIMIAR
  end
end
