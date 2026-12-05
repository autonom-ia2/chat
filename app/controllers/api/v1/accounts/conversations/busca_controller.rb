# #3408 — a lupa da conversa: as mensagens desta conversa que têm as palavras, da mais recente para a mais antiga.
#   GET /api/v1/accounts/:account_id/conversations/:conversation_id/busca?q=boleto&antes_de=123
#   { "payload": [mensagem, ...], "tem_mais": true }
# Só leitura, para quem já vê a conversa (inclusive quem só lê, view?). A regra mora em SearchService::MensagensDaConversa.
class Api::V1::Accounts::Conversations::BuscaController < Api::V1::Accounts::Conversations::BaseController
  def show
    @mensagens, @tem_mais = SearchService::MensagensDaConversa.new(
      conversa: @conversation, texto: params[:q], antes_de: params[:antes_de]
    ).pagina
  end
end
