# Prepend em WebhookJob (#3326): com o conector da caixa desligado, enquanto um membro reconecta, nada do painel vai para o
# WhatsApp. A resposta escrita nesse intervalo fica como não enviada, com o motivo, e nunca sai pelo celular errado. Fica por
# dentro da Waha::VerificacaoDeOrigem e por fora do Waha::AgendaNoWebhook, que já fala com o motor.
module Waha::Conexoes::EnvioSuspenso
  DA_CAIXA = 'api_inbox_webhook'.freeze
  ENVIO = 'message_created'.freeze

  def self.suspenso?(payload, webhook_type)
    return false unless webhook_type.to_s == DA_CAIXA

    inbox_id = payload.to_h.with_indifferent_access.dig(:inbox, :id)
    inbox_id.present? && Waha::Conexao.conector_desligado?(inbox_id)
  end

  # Só o que ia para o cliente: recebida, nota e o que saiu pelo celular ficam como estão.
  def self.marcar_nao_enviada(payload)
    dados = payload.to_h.with_indifferent_access
    return unless dados[:event] == ENVIO

    message = Message.find_by(id: dados[:id])
    return if message.nil? || message.incoming? || message.private? || message.failed? || message.content_attributes.to_h['external_echo']

    motivo = I18n.t('waha.conexao.envio_suspenso', locale: message.account.locale, default: I18n.t('waha.conexao.envio_suspenso'))
    Messages::StatusUpdateService.new(message, 'failed', motivo).perform
  end

  def perform(url, payload, webhook_type = :account_webhook, secret: nil, delivery_id: nil)
    return super unless Waha::Conexoes::EnvioSuspenso.suspenso?(payload, webhook_type)

    Waha::Conexoes::EnvioSuspenso.marcar_nao_enviada(payload)
  end
end
