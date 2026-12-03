# Prepend em Api::V1::Accounts::Conversations::MessagesController (#3326): o reenvio numa caixa WAHA.
# - Com o conector desligado, responde com o motivo, e a mensagem continua como não enviada. O painel pinta como enviada toda
#   resposta de sucesso.
# - Com ele ligado, o reenvio precisa sair. Da atualização, o conector só lê como reenvio a que traz `external_error`
#   (Waha::OperacaoInterna.evento_lido?), e o reenvio do Chatwoot apaga essa chave na mesma transação. Aqui ela volta antes do
#   fim da transação: um toque, uma gravação e um pedido só ao conector. Dois pedidos poderiam repetir uma mídia demorada.
module Waha::Conexoes::Reenvio
  def self.prepended(controller)
    controller.before_action :recusar_reenvio_suspenso, only: :retry
  end

  private

  def recusar_reenvio_suspenso
    return unless Waha::Conexao.conector_desligado?(@conversation.inbox_id)

    render_could_not_create_error(Waha::Conexoes::EnvioSuspenso.motivo(@conversation.account))
  end

  def claim_message_retry
    return super unless @conversation.inbox.channel.try(:waha_provider?)

    message.transaction do
      super.tap do |reenviar|
        message.update!(content_attributes: message.content_attributes.to_h.merge('external_error' => nil)) if reenviar
      end
    end
  end
end
