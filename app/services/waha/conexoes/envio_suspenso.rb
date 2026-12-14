# Prepend em WebhookJob (#3326): com o conector da caixa desligado, enquanto um membro reconecta, nada do painel vai para o
# WhatsApp. A resposta escrita nesse intervalo fica como não enviada, com o motivo, e nunca sai pelo celular errado. Fica por
# dentro da Waha::VerificacaoDeOrigem e por fora do Waha::AgendaNoWebhook, que já fala com o motor.
module Waha::Conexoes::EnvioSuspenso
  DA_CAIXA = 'api_inbox_webhook'.freeze

  def self.suspenso?(payload, webhook_type)
    return false unless webhook_type.to_s == DA_CAIXA

    inbox_id = payload.to_h.with_indifferent_access.dig(:inbox, :id)
    inbox_id.present? && Waha::Conexao.conector_desligado?(inbox_id)
  end

  # Só o que ia para o cliente: a mensagem nova e o reenvio, que chega ao conector como atualização
  # (Waha::OperacaoInterna.evento_lido?). Recebida, nota e o que saiu pelo celular ficam como estão.
  def self.marcar_nao_enviada(payload)
    dados = payload.to_h.with_indifferent_access
    return unless Waha::OperacaoInterna.evento_lido?(dados)

    message = Message.find_by(id: dados[:id])
    Messages::StatusUpdateService.new(message, 'failed', motivo(message.account)).perform if message && ia_para_o_cliente?(message)
  end

  # Entregue e lida já saíram; a editada saiu com o texto anterior.
  def self.ia_para_o_cliente?(message)
    return false if message.incoming? || message.private? || message.content_attributes.to_h['external_echo']

    message.sent? && !message.deleted && message.content_attributes[Waha::RichNative::Edits::HISTORY_KEY].blank?
  end

  def self.motivo(account)
    I18n.t('waha.conexao.envio_suspenso', locale: account.locale, default: I18n.t('waha.conexao.envio_suspenso'))
  end

  def perform(url, payload, webhook_type = :account_webhook, secret: nil, delivery_id: nil)
    return super unless Waha::Conexoes::EnvioSuspenso.suspenso?(payload, webhook_type)

    Waha::Conexoes::EnvioSuspenso.marcar_nao_enviada(payload)
  end
end
