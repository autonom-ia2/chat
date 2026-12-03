# Leva adiante a reconexão que um membro da caixa pediu (#3326), um passo por vez, até terminar, vencer ou outra pessoa
# assumir. O pedido some sozinho do Redis, então o job sempre para.
class Waha::Conexoes::AcompanharReconexaoJob < ApplicationJob
  queue_as :high

  ESPERA = 5.seconds

  def self.daqui_a_pouco(inbox_id, pedido_id)
    set(wait: ESPERA).perform_later(inbox_id, pedido_id)
  end

  def perform(inbox_id, pedido_id)
    inbox = Inbox.find_by(id: inbox_id)
    return if inbox.nil?

    self.class.daqui_a_pouco(inbox_id, pedido_id) if continuar?(inbox, pedido_id)
  end

  private

  # O motor ou o painel não respondeu: tenta no próximo passo, enquanto o pedido existir.
  def continuar?(inbox, pedido_id)
    Waha::Conexoes::Reconexao.new(inbox).avancar!(pedido_id)
  rescue Waha::Client::Error, Waha::Conexoes::Conector::NaoConfirmado => e
    Rails.logger.error("[waha][reconexao] passo falhou inbox=#{inbox.id}: #{e.class}")
    Waha::Conexoes::Pedido.new(inbox.id).atual.to_h['id'] == pedido_id
  end
end
