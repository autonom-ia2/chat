# A fala da agente a caminho do cliente (#3530, contrato v1 §2.4 e §2.5). A OpenAI manda o áudio em rajadas; aqui ele
# espera numa fila e sai para o motor um quadro de 60 ms por vez, no ritmo do relógio, para o cliente ouvir sem picotar.
# Sem fala na fila, sai silêncio, como o microfone do navegador. Quando o cliente começa a falar, a fila esvazia na hora
# (a saudação também) e `interromper` diz qual fala estava tocando e quanto dela o cliente ouviu, para a OpenAI cortar a
# resposta no mesmo ponto. Uma resposta pode trazer mais de uma fala: cada trecho da fila sabe de qual fala é.
class Waha::Ligacoes::Ia::Saida
  Audio = Waha::Ligacoes::Ia::Audio

  def initialize
    @trechos = [] # [[item_id, pcm 16 kHz]], na ordem em que tocam; item nil é a saudação pré-gerada
    @resto = ''.b
    @item_chegando = nil
    @item_tocando = nil
    @tocado = 0
    @cortados = Set.new # falas cortadas pelo cliente: o resto delas que ainda chega não toca
  end

  # Um pedaço da fala (24 kHz, base64 como vem da Realtime) do item `item_id`.
  def acrescentar(base64, item_id)
    return if @cortados.include?(item_id)

    @resto = ''.b if item_id != @item_chegando
    @item_chegando = item_id
    bruto = @resto + Base64.decode64(base64.to_s)
    inteiro = bruto.bytesize - (bruto.bytesize % Audio::BLOCO_DA_DESCIDA)
    @resto = bruto.byteslice(inteiro..) || ''.b
    enfileirar(item_id, Audio.descer(bruto.byteslice(0, inteiro)))
  end

  # A saudação pré-gerada já vem em 16 kHz.
  def acrescentar_pcm(pcm)
    enfileirar(nil, pcm)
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

  def tocando?
    @trechos.any?
  end

  # [item_id, ms já tocados] da fala cortada; nil se nada tocava ou se era a saudação (que esvazia do mesmo jeito).
  # A fala que ainda chegava também fica cortada: os pedaços dela já a caminho não voltam à fila.
  def interromper
    @cortados << @item_chegando if @item_chegando
    return unless tocando?

    item = @trechos.first[0]
    @cortados << item if item
    cortada = [item, item == @item_tocando ? Audio.ms(@tocado) : 0] if item
    @trechos = []
    @resto = ''.b
    cortada
  end

  private

  def enfileirar(item, pcm)
    return if pcm.empty?

    ultimo = @trechos.last
    return ultimo[1] << pcm if ultimo && ultimo[0] == item

    @trechos << [item, pcm.b]
  end

  def contar(item, bytes)
    if item != @item_tocando
      @item_tocando = item
      @tocado = 0
    end
    @tocado += bytes
  end
end
