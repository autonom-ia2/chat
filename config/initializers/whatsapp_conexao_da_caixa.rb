# frozen_string_literal: true

# #3326 — com o conector da caixa WAHA desligado, nada do painel sai (Waha::Conexoes::EnvioSuspenso). O nome do arquivo
# decide a ordem: carrega depois do whatsapp_agenda_do_contato.rb (fica por fora dele) e antes do
# whatsapp_verificacao_de_origem.rb, que precisa ser o mais externo. O spec confere.
Rails.application.config.to_prepare do
  WebhookJob.prepend(Waha::Conexoes::EnvioSuspenso) unless WebhookJob <= Waha::Conexoes::EnvioSuspenso

  WebhookListener.prepend(Waha::Conexoes::SoReenvioPedido) unless WebhookListener <= Waha::Conexoes::SoReenvioPedido

  mensagens = Api::V1::Accounts::Conversations::MessagesController
  mensagens.prepend(Waha::Conexoes::Reenvio) unless mensagens <= Waha::Conexoes::Reenvio
end
