# #3326 — o membro da caixa reconecta o WhatsApp dela (Waha::Conexoes::Reconexao). Permissão própria
# (InboxPolicy#reconnect_whatsapp?): quem gerencia usa WahaInboxesController, e quem recebeu convite, InviteConnectionsController.
class Api::V1::Accounts::WahaMemberConnectionsController < Api::V1::Accounts::BaseController
  before_action :fetch_inbox

  def connection
    render json: Waha::Conexoes::Situacao.new(@inbox).json
  end

  def reconnect
    Waha::Conexoes::Reconexao.new(@inbox).pedir!(Current.user)
    render json: { status: 'connecting' }
  rescue Waha::Conexoes::Reconexao::Recusa => e
    render json: { error: e.message }, status: :unprocessable_entity
  end

  private

  def fetch_inbox
    @inbox = Current.account.inboxes.find(params[:inbox_id])
    authorize @inbox, :reconnect_whatsapp?
  end
end
