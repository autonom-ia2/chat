# A fala da agente a caminho do cliente (#3530, contrato v1 §2.4 e §2.5). O motor de voz manda o áudio em rajadas, já em
# PCM 16 kHz; aqui ele espera numa fila e sai para o motor um quadro de 60 ms por vez, no ritmo do relógio, para o
# cliente ouvir sem picotar. Sem fala na fila, sai silêncio, como o microfone do navegador. Quando o cliente começa a
# falar, a fila esvazia na hora (a saudação também) e `interromper` diz qual fala estava tocando e quanto dela o cliente
# ouviu, para o motor de voz cortar a resposta no mesmo ponto (e não deixar voltar o resto dela que ainda chega). Uma
# resposta pode trazer mais de uma fala: cada trecho da fila sabe de qual fala é.
class Waha::Ligacoes::Ia::Saida
  Audio = Waha::Ligacoes::Ia::Audio

  def initialize
    @trechos = [] # [[item_id, pcm 16 kHz]], na ordem em que tocam; item nil é a saudação pré-gerada
    @item_tocando = nil
    @tocado = 0
  end

  # Um pedaço da fala `item_id` (o nome que o motor de voz dá a ela), em PCM 16 kHz. Sem `item_id`, é a saudação
  # pré-gerada.
  def acrescentar(pcm, item_id = nil)
    return if pcm.empty?

    ultimo = @trechos.last
    return ultimo[1] << pcm if ultimo && ultimo[0] == item_id

    @trechos << [item_id, pcm.b]
  end

  # O próximo quadro para o motor (sempre do tamanho certo).
  def quadro
    pedaco = ''.b
    while pedaco.bytesize < Audio::QUADRO && (trecho = @trechos.first)
      parte = trecho[1].byteslice(0, Audio::QUADRO - pedaco.bytesize)
      trecho[1] = trecho[1].byteslice(parte.bytesize..)
      @trechos.shift if trecho[1].empty?
      contar(trecho[0], parte.bytesize)
      pedaco << parte
    end
    return Audio::SILENCIO if pedaco.empty?

    pedaco + ("\x00".b * (Audio::QUADRO - pedaco.bytesize))
  end

  # As falas na fila, que um corte descarta.
  def falas_na_fila
    @trechos.filter_map(&:first).uniq
  end

  def tocando?
    @trechos.any?
  end

  # [item_id, ms já tocados] da fala cortada; nil se nada tocava ou se era a saudação (que esvazia do mesmo jeito).
  def interromper
    return unless tocando?

    item = @trechos.first[0]
    cortada = [item, item == @item_tocando ? Audio.ms(@tocado) : 0] if item
    @trechos = []
    cortada
  end

  private

  def contar(item, bytes)
    if item != @item_tocando
      @item_tocando = item
      @tocado = 0
    end
    @tocado += bytes
  end
end
