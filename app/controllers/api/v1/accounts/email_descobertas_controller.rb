# #3793 (PR 4): o provedor do e-mail descoberto pelo endereço, para a tela de conectar e-mail pedir só a senha.
# Quem pode criar caixa pode perguntar. A descoberta depende só do domínio; da conta, vem só se a chave do Google ou da
# Microsoft salva nela nunca conectou um e-mail (sem o ID nem o segredo), para quem não lê as integrações saber que
# vale pedir uma conferida antes de entrar.
class Api::V1::Accounts::EmailDescobertasController < Api::V1::Accounts::BaseController
  before_action -> { authorize(Inbox, :create?) }

  def show
    achado = EmailConexao::Descoberta.new(params[:email].to_s.first(254)).call
    render json: achado.merge(chave_da_conta(achado[:entrada]))
  end

  private

  def chave_da_conta(entrada)
    return {} unless AccountEmailOauthApp::PROVIDERS.include?(entrada)

    creds = ::EmailOauth::CredentialResolver.new(Current.account, entrada).credentials
    return {} unless creds[:source] == 'account'

    { chave_nunca_usada: AccountEmailOauthApp.caixas_da_chave(Current.account, entrada, creds[:client_id]).none? }
  end
end
