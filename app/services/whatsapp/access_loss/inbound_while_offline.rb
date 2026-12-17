# #3980 — A caixa marcada "precisa reconectar" descarta o que chega (`channel_is_inactive?`). Quando a marca veio do número
# fora do ar (`status: DISCONNECTED`), uma mensagem que chega prova que o número voltou: ela entra, e a próxima releitura
# da saúde (`HealthCheck`, a cada 10 minutos) apaga a marca. Nos outros casos (token vencido, acesso retirado, aviso da
# Meta) nada muda. Prepended em `Webhooks::WhatsappEventsJob`.
module Whatsapp::AccessLoss::InboundWhileOffline
  private

  def channel_is_inactive?(channel)
    inativa = super
    return inativa unless inativa && channel.present? && channel.account.active?

    !Whatsapp::AccessLoss::HealthCheck.fora_do_ar?(channel)
  end
end
