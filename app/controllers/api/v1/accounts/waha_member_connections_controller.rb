# #3326 — o membro da caixa reconecta o WhatsApp dela (Waha::Conexoes::Reconexao). Permissão própria
# (InboxPolicy#reconnect_whatsapp?): quem gerencia usa WahaInboxesController, e quem recebeu convite, InviteConnectionsController.
class Api::V1::Accounts::WahaMemberConnectionsController < Api::V1::Accounts::BaseController
  include Api::V1::Accounts::Concerns::ConectorDaCaixa

  before_action :fetch_inbox

  def connection
    render json: Waha::Conexoes::Situacao.new(@inbox).json
  end

  def reconnect
    Waha::Conexoes::Reconexao.new(@inbox).pedir!(Current.user)
    render json: { status: 'connecting' }
  rescue Waha::Conexoes::Reconexao::Recusa => e
    render json: { error: e.message }, status: e.message == 'engine_unavailable' ? :service_unavailable : :unprocessable_entity
  end

  # #3407 E13: o código para conectar sem o QR Code, só com o pedido deste membro mostrando o QR.
  def request_code
    render json: { code: Waha::Conexoes::CodigoDePareamento.new(@inbox, membro: true).pedir! }
  rescue Waha::Conexoes::CodigoDePareamento::Recusa => e
    render json: { error: e.message }, status: :unprocessable_entity
  rescue Waha::Client::Error => e
    Rails.logger.error("[waha][codigo] falhou inbox=#{@inbox.id}: #{e.class}")
    render_engine_error(e, 'code_failed')
  end

  private

  def fetch_inbox
    @inbox = Current.account.inboxes.find(params[:inbox_id])
    authorize @inbox, :reconnect_whatsapp?
  end
end
