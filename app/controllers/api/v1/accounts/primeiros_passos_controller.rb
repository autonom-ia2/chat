# Primeiros passos junto com o Guia (#4087). Sem a flag da conta, ou para quem não é administrador, a rota não existe.
class Api::V1::Accounts::PrimeirosPassosController < Api::V1::Accounts::BaseController
  include DeferInteractiveAi

  before_action :ensure_liberado

  # Onde a pessoa parou: a empresa e o que já está montado.
  def show
    render json: Onboarding::Montagem::Retrato.new(Current.account).to_h
  end

  # Uma etapa do trabalho (`Montagem::NaFila::ETAPAS`), feita na fila.
  def create
    return render json: { error: 'etapa' }, status: :unprocessable_entity unless Onboarding::Montagem::NaFila::ETAPAS.include?(params[:etapa])

    defer_interactive_ai(Onboarding::Montagem::NaFila::OPERACAO, params.permit(:etapa, :candidata, :conta, :pedido).to_h)
  end

  # "Não é a minha empresa": o que estava sendo montado para ela não vale mais, nem se a pessoa sair agora.
  def destroy
    Onboarding::Montagem::Ficha.new(Current.account).recusar_empresa
    head :ok
  end

  private

  def ensure_liberado
    head :not_found unless Onboarding::Montagem::NaFila.liberada?(Current.account, Current.account_user)
  end
end
