# #3326 — trazer para o painel as conversas do período em que o WhatsApp da caixa ficou desconectado. Uma API só para as três
# telas de conexão (a de quem gerencia, a do convite e a do membro): pode quem pode reconectar a caixa.
class Api::V1::Accounts::WahaTrazidasController < Api::V1::Accounts::BaseController
  before_action :fetch_inbox

  def show
    render json: oferta
  end

  def create
    pedido.novo!(periodo: params[:periodo], dia: params[:dia], grupos: ActiveModel::Type::Boolean.new.cast(params[:grupos]) || false)
    render json: oferta
  rescue Waha::Trazidas::Recusa => e
    render json: { error: e.message }, status: :unprocessable_entity
  end

  def continuar
    pedido.continuar!
    render json: oferta
  rescue Waha::Trazidas::Recusa => e
    render json: { error: e.message }, status: :unprocessable_entity
  end

  private

  def fetch_inbox
    @inbox = Current.account.inboxes.find(params[:inbox_id])
    raise Pundit::NotAuthorizedError unless Waha::Conexoes::QuemReconecta.new(@inbox).caminho(Current.user, Current.account_user)
  end

  def pedido
    Waha::Trazidas::Pedir.new(@inbox, Current.user)
  end

  def oferta
    Waha::Trazidas::Oferta.new(@inbox).json
  end
end
