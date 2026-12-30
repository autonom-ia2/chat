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

    Waha::MensagemAtrasadaJob.set(wait: Waha::MensagemAtrasada::ESPERA).perform_later(message, na_fila: true)
    true
  end

  # Entrega ao bloco, na ordem, as que já podem ir: até `message` e as de trás dela, parando na próxima atrasada que
  # ainda espera a vez. Cada uma só sai depois de entregue: se o bloco falhar, ela continua na frente, e quem chega
  # enquanto isso fica atrás. Quem chama segura a `trava` da conversa.
  def self.soltar(message)
    chave = chave(message)
    while (id = Redis::Alfred.lrange(chave, 0, 0).first)
      primeira = Message.find_by(id: id)
      break if primeira && primeira != message && esperando?(primeira)

      yield primeira if primeira
      Redis::Alfred.lrem(chave, id)
    end
  end

  def self.tirar(message) = Redis::Alfred.lrem(chave(message), message.id)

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

  def self.chave(message) = format(CHAVE, conversa: message.conversation_id)

  private_class_method :entrou?, :esperando?, :chave
end
