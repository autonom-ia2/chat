# #4265: o robô de fora recebe as mensagens do cliente na ordem em que ele escreveu. A atrasada espera um pouco
# (Waha::MensagemAtrasada::ESPERA) e, enquanto ela espera, as seguintes da mesma conversa ficam atrás dela. Sem atrasada
# esperando, ninguém espera.
#
# A fila é uma lista no Redis, por conversa. Cada mensagem dela tem o seu Waha::MensagemAtrasadaJob: se o job da
# primeira se perder, o da seguinte solta as duas.
class Waha::FilaDoRoboDeFora
  CHAVE = 'waha:fila_do_robo_de_fora:%<conversa>d'.freeze
  TTL = 1.day

  # -> true quando a mensagem ficou na fila (e o job dela, marcado).
  def self.segurar?(message)
    return false unless message.incoming? && Waha::RichNative::Inbound.waha_inbox?(message)
    return false unless entrou?(message)

    Waha::MensagemAtrasadaJob.set(wait: Waha::MensagemAtrasada::ESPERA).perform_later(message)
    true
  end

  # Entrega ao bloco, na ordem, as que já podem ir: até `message` e as de trás dela, parando na próxima atrasada que
  # ainda espera a vez. Cada uma só sai depois de entregue: se o bloco falhar, ela continua na frente, e quem chega
  # enquanto isso fica atrás. Quem chama segura a `trava` da conversa.
  def self.soltar(message)
    # Nunca passou pela fila: o job foi agendado pela versão anterior, que não tinha fila.
    yield message unless conhecida?(message)

    while (id = da_frente(message))
      primeira = Message.find_by(id: id)
      break if primeira && primeira != message && esperando?(primeira)

      yield primeira if primeira
      tirar(message, id)
    end
  end

  # O job de `message` esgotou as tentativas. A da frente ganha um job novo, porque o dela pode ter acabado também.
  def self.desistir(message, tirar_da_fila:)
    tirar(message, message.id.to_s) if tirar_da_fila
    proxima = Message.find_by(id: da_frente(message))
    Waha::MensagemAtrasadaJob.set(wait: Waha::MensagemAtrasada::ESPERA).perform_later(proxima) if proxima
  end

  def self.trava(message) = "#{chave(message)}:trava"

  # A atrasada sempre entra; a que chegou na hora, só atrás de outra (`rpushx`: só se a lista existe).
  def self.entrou?(message)
    comando = Waha::MensagemAtrasada.atrasada?(message) ? :rpush : :rpushx
    chave = chave(message)
    entrou = Redis::Alfred.with { |conn| conn.public_send(comando, chave, message.id.to_s) }.positive?
    Redis::Alfred.expire(chave, TTL.to_i) if entrou
    entrou
  end

  def self.esperando?(message)
    Waha::MensagemAtrasada.atrasada?(message) && message.created_at + Waha::MensagemAtrasada::ESPERA > Time.current
  end

  def self.da_frente(message) = Redis::Alfred.lrange(chave(message), 0, 0).first

  # A marca de que saiu vem antes: sem ela, o job da própria mensagem a trataria como nunca vista.
  def self.tirar(message, id)
    Redis::Alfred.setex(saiu(message, id), 1, TTL)
    Redis::Alfred.lrem(chave(message), id)
  end

  def self.conhecida?(message)
    id = message.id.to_s
    Redis::Alfred.lrange(chave(message)).include?(id) || Redis::Alfred.exists?(saiu(message, id))
  end

  def self.saiu(message, id) = "#{chave(message)}:saiu:#{id}"

  def self.chave(message) = format(CHAVE, conversa: message.conversation_id)

  private_class_method :entrou?, :esperando?, :da_frente, :tirar, :conhecida?, :saiu, :chave
end
