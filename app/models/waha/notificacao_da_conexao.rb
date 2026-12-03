# O aviso "o WhatsApp da caixa caiu" (#3326) dentro do model de notificação do Chatwoot, no molde do
# Carteira::NotificacaoDaRenovacao: o título, o texto e a entrega só no painel. O e-mail sai à parte
# (Waha::Conexoes::Aviso), fora das preferências.
#
# O ator é a Waha::Conexao, e o texto acompanha o estado dela: caiu, continua fora, voltou.
module Waha::NotificacaoDaConexao
  def push_message_title
    return super unless whatsapp_conexao?

    Waha::Conexoes::Textos.new(primary_actor).titulo_do_sino
  end

  def push_message_body
    return super unless whatsapp_conexao?

    Waha::Conexoes::Textos.new(primary_actor).sino
  end

  private

  def process_notification_delivery
    return super unless whatsapp_conexao?

    Notification::RemoveDuplicateNotificationJob.perform_later(self)
  end
end
