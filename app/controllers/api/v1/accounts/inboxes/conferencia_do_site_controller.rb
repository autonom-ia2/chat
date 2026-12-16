# #3930 — a tela de conectar o site pede (POST) e consulta (GET) a conferência do código na página. Só para quem edita a
# caixa. Nenhum endereço é aceito: vale o gravado no canal. A resposta é só o estado, sem nada da página nem do erro.
class Api::V1::Accounts::Inboxes::ConferenciaDoSiteController < Api::V1::Accounts::BaseController
  before_action :fetch_inbox

  def show
    render json: { estado: conferencia.estado }
  end

  def create
    estado = conferencia.pedir
    render json: { estado: estado }, status: estado == Widget::ConferenciaDoSite::LIMITE ? :too_many_requests : :ok
  end

  private

  def fetch_inbox
    inbox = Current.account.inboxes.find(params[:inbox_id])
    authorize inbox, :update?
    return head :not_found unless inbox.web_widget?

    @web_widget = inbox.channel
  end

  def conferencia
    @conferencia ||= Widget::ConferenciaDoSite.new(@web_widget)
  end
end
