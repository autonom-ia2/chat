# Prepend em Api::V1::Accounts::Conversations::MessagesController (#3326): o reenvio numa caixa WAHA.
# - Com o conector desligado, responde com o motivo, e a mensagem continua como não enviada. O painel pinta como enviada toda
#   resposta de sucesso.
# - Com ele ligado, o reenvio precisa sair. Da atualização, o conector só lê como reenvio a que traz `external_error`
#   (Waha::OperacaoInterna.evento_lido?), e o reenvio do Chatwoot apaga essa chave na mesma transação. Aqui ela volta antes do
#   fim da transação: um toque, uma gravação e um pedido só ao conector. Dois pedidos poderiam repetir uma mídia demorada.
#   A atualização seguinte não leva a chave de novo ao conector (Waha::Conexoes::SoReenvioPedido). A marca da falha que o
#   conector avisou (Waha::NotaDeEnvio::MARCA) sai aqui: com ela, o pedido não chegaria ao conector.
# - A resposta continua citando a mensagem que citava: é do `in_reply_to` que o conector tira a citação, e o reenvio do Chatwoot
#   também o apaga (#3373).
module Waha::Conexoes::Reenvio
  CITACAO = %w[in_reply_to in_reply_to_external_id].freeze

  def self.prepended(controller)
    controller.before_action :recusar_reenvio_suspenso, only: :retry
  end

  private

  def recusar_reenvio_suspenso
    return unless Waha::Conexao.conector_desligado?(@conversation.inbox_id)

    render_could_not_create_error(Waha::Conexoes::EnvioSuspenso.motivo(@conversation.account))
  end

  def retry_content_attributes
    return super unless caixa_waha?

    message.content_attributes.to_h.slice(*CITACAO).merge(super)
  end

  def claim_message_retry
    return super unless caixa_waha?

    message.transaction do
      super.tap do |reenviar|
        next unless reenviar

        message.update!(content_attributes: message.content_attributes.to_h.except(Waha::NotaDeEnvio::MARCA).merge('external_error' => nil))
      end
    end
  end

  def caixa_waha?
    @conversation.inbox.channel.try(:waha_provider?)
  end
end
