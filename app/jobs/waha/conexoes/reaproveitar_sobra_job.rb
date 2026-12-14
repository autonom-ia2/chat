# A sobra de uma caixa que não existe mais, vista ao abrir a tela de conexão (#3407 frente D). A tela consulta a cada 3 s e prende
# uma das poucas linhas do servidor web: ela só pede, e o reaproveitamento roda aqui, um por caixa de cada vez.
# Falhou: a tela mostra o botão de reconectar, que refaz direto e diz o motivo, e só pede de novo depois de ESPERA.
class Waha::Conexoes::ReaproveitarSobraJob < ApplicationJob
  queue_as :default

  ESPERA = 2.minutes

  def self.pedir!(inbox, user)
    return false if falhou?(inbox)
    return true unless Redis::Alfred.set(chave(inbox), 1, nx: true, ex: ESPERA.to_i)

    perform_later(inbox.id, user&.id)
    true
  end

  def self.falhou?(inbox) = Redis::Alfred.exists?(chave(inbox, :falhou))

  def self.chave(inbox, marca = :pedido) = "waha:conexoes:reaproveitar_sobra:#{marca}:#{inbox.id}"

  def perform(inbox_id, user_id)
    inbox = Inbox.find_by(id: inbox_id)
    return if inbox.nil?

    Waha::Conexoes::PorQuemGerencia.new(inbox).reaproveitar_sobra!(User.find_by(id: user_id))
  rescue StandardError => e
    Redis::Alfred.set(self.class.chave(inbox, :falhou), 1, ex: ESPERA.to_i) if inbox
    Rails.logger.warn("[Waha] leftover not reused inbox=#{inbox_id}: #{e.class}")
  ensure
    Redis::Alfred.delete(self.class.chave(inbox)) if inbox
  end
end
