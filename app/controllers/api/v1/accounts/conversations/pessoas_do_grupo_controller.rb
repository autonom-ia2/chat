# As pessoas do grupo, para marcar com @ na resposta (#3329).
#   GET /api/v1/accounts/:account_id/conversations/:conversation_id/pessoas_do_grupo
#   { "payload": [{ "id": "100000000000001@lid", "name": "Ana Souza", "phone_number": "+5511900000001" }] }
# 404 quando a conversa não é de grupo em caixa WAHA comum com a flag `whatsapp_rich_native`; 503 quando o motor não
# respondeu. É só leitura, para quem já vê a conversa, e nada do envio depende dela.
class Api::V1::Accounts::Conversations::PessoasDoGrupoController < Api::V1::Accounts::Conversations::BaseController
  def show
    return head :not_found unless Waha::MarcacaoNoGrupo.vale?(@conversation)

    render json: { payload: Waha::PessoasDoGrupo.new(@conversation).lista }
  rescue Waha::PessoasDoGrupo::SemResposta => e
    Rails.logger.warn("[waha] pessoas do grupo conversation=#{@conversation.id} #{e.message}")
    head :service_unavailable
  end
end
