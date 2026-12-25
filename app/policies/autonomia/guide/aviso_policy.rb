# Os avisos do Guia (#935): cada um vê só os dele (o controller filtra). Recebe o administrador e, por função, quem vê os
# custos da conta e quem cuida das integrações (`AcessoDoTurno#recebe_aviso?`).
class Autonomia::Guide::AvisoPolicy < Autonomia::Guide::VigiaPolicy
  def index? = recebe?
  def update? = recebe?

  private

  def recebe?
    %w[financial_view integration_manage].any? { |chave| account_user&.permission_granted?(chave) }
  end
end
