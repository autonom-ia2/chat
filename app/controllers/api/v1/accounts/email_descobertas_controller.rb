# #3793 (PR 4): o provedor do e-mail descoberto pelo endereço, para a tela de conectar e-mail pedir só a senha.
# Quem pode criar caixa pode perguntar: a resposta depende só do domínio e não traz dado da conta.
class Api::V1::Accounts::EmailDescobertasController < Api::V1::Accounts::BaseController
  before_action -> { authorize(Inbox, :create?) }

  def show
    render json: EmailConexao::Descoberta.new(params[:email].to_s.first(254)).call
  end
end
