# Do áudio contínuo do GPT-Live, só a fala (#3659). O Live manda a saída sem parar, em pedaços de 100 ms, com o silêncio
# junto e sem dizer onde uma fala começa ou termina. Aqui cada pedaço é medido pela energia (RMS) e só passa o que é
# fala:
# - a fala começa no primeiro pedaço com voz, e leva junto o pedaço anterior. Ele é o colchão de quem toca: a Saida
#   consome quadros de 60 ms no relógio dela, e sem os 100 ms de folga faltaria áudio a cada dois quadros;
# - as pausas passam junto, até CAUDA_MS sem voz (entre duas frases da mesma fala houve até 1,4 s nas provas de
#   10/12/2026). Passou disso, a fala terminou e o silêncio não passa mais.
class Waha::Ligacoes::Ia::MotorDeVoz::FalaContinua
  Audio = Waha::Ligacoes::Ia::Audio
  # O mesmo limiar das provas: abaixo dele, o pedaço é silêncio.
  LIMIAR = 300
  CAUDA_MS = 1_500

  # Quantas falas já começaram: o número da fala em curso (ou da última).
  attr_reader :numero

  def initialize(cauda_ms: CAUDA_MS)
    @cauda_ms = cauda_ms
    @numero = 0
    @falando = false
    @quieto = 0
    @anterior = ''.b
  end

  def falando?
    @falando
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
    colchao = @anterior
    @anterior = ''.b
    [colchao + pcm, :comecou]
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
