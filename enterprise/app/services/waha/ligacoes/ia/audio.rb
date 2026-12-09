# O áudio entre o motor e a OpenAI Realtime (#3530, contrato v1 §2.3). Os dois falam PCM s16le mono: o motor a 16 kHz,
# em quadros de 60 ms (1.920 bytes), e a Realtime a 24 kHz. Reamostragem linear; na descida (24 → 16 kHz) cada amostra
# nova é a média das vizinhas, que segura o chiado do que passaria de 8 kHz.
module Waha::Ligacoes::Ia::Audio
  MOTOR = 16_000
  REALTIME = 24_000
  QUADRO_MS = 60
  QUADRO = MOTOR * 2 * QUADRO_MS / 1000
  SILENCIO = ("\x00".b * QUADRO).freeze
  # Na descida, só blocos inteiros de 3 amostras (6 bytes) a 24 kHz viram exatamente 2 a 16 kHz.
  BLOCO_DA_DESCIDA = 6

  module_function

  # 16 kHz -> 24 kHz (o quadro de 960 amostras vira 1.440).
  def subir(pcm)
    amostras = pcm.unpack('s<*')
    return ''.b if amostras.empty?

    ultima = amostras.size - 1
    Array.new(amostras.size * 3 / 2) do |i|
      posicao = i * 2 / 3.0
      antes = posicao.floor
      fracao = posicao - antes
      depois = [antes + 1, ultima].min
      (amostras[antes] + ((amostras[depois] - amostras[antes]) * fracao)).round
    end.pack('s<*')
  end

  # 24 kHz -> 16 kHz. Recebe só múltiplos de BLOCO_DA_DESCIDA (quem chama guarda o resto para o próximo pedaço).
  def descer(pcm)
    pcm.unpack('s<*').each_slice(3).flat_map do |a, b, c|
      [(((2 * a) + b) / 3.0).round, ((b + c) / 2.0).round]
    end.pack('s<*')
  end

  def ms(bytes, taxa: MOTOR)
    bytes * 1000 / (taxa * 2)
  end
end
