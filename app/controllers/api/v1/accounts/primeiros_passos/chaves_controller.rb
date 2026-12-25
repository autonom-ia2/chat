# A chave da OpenAI da pessoa, na última etapa dos Primeiros passos (#4087, `Onboarding::Chave::Etapa`). Com `api_key`, a que
# ela colou; sem, a que já está guardada. A chave nunca volta para a tela.
class Api::V1::Accounts::PrimeirosPassos::ChavesController < Api::V1::Accounts::BaseController
  before_action :ensure_liberado

  def create
    etapa = Onboarding::Chave::Etapa.new(Current.account)
    render json: { situacao: params[:api_key].present? ? etapa.receber(params[:api_key]) : etapa.conferir }
  end

  private

  def ensure_liberado
    head :not_found unless Onboarding::Montagem::NaFila.liberada?(Current.account, Current.account_user)
  end
end
