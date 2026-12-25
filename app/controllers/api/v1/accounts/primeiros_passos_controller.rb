# Primeiros passos junto com o Guia (#4087). Sem a flag da conta, ou para quem não é administrador, a rota não existe.
class Api::V1::Accounts::PrimeirosPassosController < Api::V1::Accounts::BaseController
  include DeferInteractiveAi

  before_action :ensure_liberado

  # Onde a pessoa parou: a empresa, o que já está montado e a caixa do teste, ou da chave que falta.
  def show
    no_meio = [Onboarding::Chave::Etapa.new(Current.account).espera, Autonomia::Agents::Teste.new(Current.account).marca]
    caixa_id = no_meio.compact.filter_map { |marca| marca['caixa_id'] }.first
    render json: Onboarding::Montagem::Retrato.new(Current.account).to_h.merge({ caixa_do_teste: caixa_id }.compact)
  end

  # Uma etapa do trabalho (`Montagem::NaFila::ETAPAS`), feita na fila. Com a mesma `vez`, é o mesmo pedido: a rede caiu e a
  # tela mandou de novo.
  def create
    return render json: { error: 'etapa' }, status: :unprocessable_entity unless Onboarding::Montagem::NaFila::ETAPAS.include?(params[:etapa])

    ja_pedido = Redis::Alfred.get(chave_da_vez) if params[:vez].present?
    return render json: ja_pedido, status: :accepted if ja_pedido.present?

    pedido = params.permit(:etapa, :candidata, :conta, :pedido, :tela, :oficial, :no_celular, :caixa).to_h
    defer_interactive_ai(Onboarding::Montagem::NaFila::OPERACAO, com_as_recusas(pedido))
    Redis::Alfred.set(chave_da_vez, response.body, ex: Crm::Ai::InteractiveRequest::TTL.to_i) if params[:vez].present?
  end

  # "Não é a minha empresa": o que estava sendo montado para ela não vale mais, nem se a pessoa sair agora.
  def destroy
    Onboarding::Montagem::NaFila.recusar(Current.account, Current.user)
    head :ok
  end

  private

  # As de agora: se ela desistir antes de o pedido rodar, ele não vale mais.
  def com_as_recusas(pedido)
    pedido.merge(recusas: Onboarding::Montagem::Ficha.new(Current.account).recusas)
  end

  def chave_da_vez
    "onboarding:primeiros_passos:vez:#{Current.account_user.id}:#{params[:vez].to_s.first(64)}"
  end

  def ensure_liberado
    head :not_found unless Onboarding::Montagem::NaFila.liberada?(Current.account, Current.account_user)
  end
end
