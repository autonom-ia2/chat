# O primeiro dia de quem não administra a conta (#4087, `Onboarding::PrimeiroDia`). Só leitura: a tela mostra o que vier e
# pergunta de novo enquanto está aberta.
class Api::V1::Accounts::PrimeirosPassos::ColegasController < Api::V1::Accounts::BaseController
  def show
    return head :not_found unless Onboarding::PrimeiroDia.liberada?(Current.account, Current.account_user)

    render json: Onboarding::PrimeiroDia.new(Current.account, Current.account_user).to_h
  end
end
