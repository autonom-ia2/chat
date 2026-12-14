# #3325 — Prepend em Api::V1::Accounts::Conversations::MessagesController: reenviar uma mensagem recusada pela verificação
# de origem, ou uma operação interna que falhou, responde com o motivo, e a mensagem continua como não enviada. O painel
# pinta como enviada toda resposta de sucesso do reenvio. Entra como before_action, sem sobrescrever `retry` (o Guia lê o
# formato da ação no método original).
module Waha::VerificacaoDeOrigem::Reenvio
  def self.prepended(controller)
    controller.before_action :verificar_origem_do_reenvio, only: :retry
  end

  private

  def verificar_origem_do_reenvio
    return unless @conversation.inbox.api?

    mensagem = @conversation.messages.find_by(id: params[:id])
    return unless mensagem

    payload = mensagem.webhook_data.merge(event: Waha::OperacaoInterna::ENVIO)
    entrega = Waha::VerificacaoDeOrigem::Entrega.new(@conversation.inbox.channel.webhook_url, payload,
                                                     Waha::VerificacaoDeOrigem::Entrega::DA_CAIXA)
    render_could_not_create_error(entrega.motivo(mensagem.account)) if entrega.operacao_ao_conector?
  end
end
