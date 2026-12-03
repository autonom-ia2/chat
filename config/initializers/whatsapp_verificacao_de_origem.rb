# frozen_string_literal: true

# #3325 — verificação de origem no canal com o conector do WAHA (Waha::VerificacaoDeOrigem). Precisa ser o prepend mais
# externo do WebhookJob: este arquivo carrega depois do whatsapp_agenda_do_contato.rb, pela ordem do nome. O spec confere.
Rails.application.config.to_prepare do
  WebhookJob.prepend(Waha::VerificacaoDeOrigem) unless WebhookJob <= Waha::VerificacaoDeOrigem

  mensagens = Api::V1::Accounts::Conversations::MessagesController
  mensagens.prepend(Waha::VerificacaoDeOrigem::Reenvio) unless mensagens <= Waha::VerificacaoDeOrigem::Reenvio
end
