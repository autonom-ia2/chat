# #3325 — Prepend em WebhookJob, o mais externo: antes de qualquer outro passo do envio, confere a origem das operações
# internas do conector do WAHA (Waha::OperacaoInterna). Só a pedida pelo nosso servidor segue. A outra não sai, e a
# mensagem fica como não enviada, com o motivo (Waha::VerificacaoDeOrigem::Entrega).
# Fica no WebhookJob porque é por ele que passa toda mensagem que vai ao conector, inclusive a atualização e o reenvio.
module Waha::VerificacaoDeOrigem
  def perform(url, payload, webhook_type = :account_webhook, secret: nil, delivery_id: nil)
    super if Waha::VerificacaoDeOrigem::Entrega.new(url, payload, webhook_type).liberada?
  end
end
