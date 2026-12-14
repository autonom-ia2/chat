# #3363 — os números das conversas que a pessoa fixou nesta conta e ainda pode ler. Quem fixa é o
# Conversations::FixarController.
class Api::V1::Accounts::ConversasFixadasController < Api::V1::Accounts::BaseController
  def index
    fixadas = Current.account.conversations.where(id: ConversaFixada.da_pessoa(Current.user, Current.account).select(:conversation_id))
    legiveis = ::Conversations::PermissionFilterService.new(fixadas, Current.user, Current.account, for_reading: true).perform

    render json: { payload: legiveis.pluck(:display_id) }
  end
end
