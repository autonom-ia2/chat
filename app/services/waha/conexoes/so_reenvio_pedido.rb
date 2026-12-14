# Prepend em WebhookListener (#3373): na caixa WAHA, o conector lê como pedido de reenvio toda atualização que traz
# `external_error`, nulo ou preenchido (Waha::OperacaoInterna.evento_lido?). A chave fica gravada na mensagem depois da falha
# ou do reenvio, e aí qualquer atualização seguinte (lida, tradução, transcrição do áudio) pediria outro envio. O conector
# pula a parte que ele sabe que saiu, mas manda a que não saiu.
# Aqui a chave só vai ao conector no evento que a mudou, e nunca em mensagem já entregue ou lida. Fora disso, o webhook da
# caixa recebe a mesma atualização sem a chave. Também não vai na falha que o próprio conector avisou (#3464,
# Waha::NotaDeEnvio::MARCA): reenviar ali é decisão de quem atende, no "Enviar de novo", que tira a marca.
# Webhooks da conta e caixas que não são WAHA não mudam, nem a mensagem gravada.
module Waha::Conexoes::SoReenvioPedido
  CHAVE = 'external_error'.freeze

  def self.sobrando?(message, mudancas)
    atributos = message.content_attributes.to_h
    return false unless message.inbox.channel.try(:waha_provider?) && atributos.key?(CHAVE)

    message.delivered? || message.read? || atributos[Waha::NotaDeEnvio::MARCA] == true || !mudou?(mudancas)
  end

  # `mudancas` é o `previous_changes` do evento. Ganhar a chave nula também é mudança: é assim que o reenvio sai
  # (Waha::Conexoes::Reenvio).
  def self.mudou?(mudancas)
    antes, depois = Array(mudancas.to_h.with_indifferent_access[:content_attributes]).map { |valor| valor.to_h.with_indifferent_access.slice(CHAVE) }
    antes != depois
  end

  def message_updated(event)
    message = extract_message_and_account(event)[0]
    return super unless Waha::Conexoes::SoReenvioPedido.sobrando?(message, event.data[:previous_changes])
    return unless message.webhook_sendable?

    payload = message.webhook_data.merge(event: 'message_updated')
    deliver_account_webhooks(payload, message.inbox.account)
    deliver_api_inbox_webhooks(payload.merge(content_attributes: payload[:content_attributes].except(CHAVE)), message.inbox)
  end
end
