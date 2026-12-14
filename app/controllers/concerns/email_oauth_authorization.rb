# #3793 — o pedido de login do e-mail (Google e Microsoft): sem a chave da conta não há login a montar; a reconexão de
# uma caixa vai no `state` e pede a permissão de trocar a credencial de uma caixa que já existe; o e-mail digitado
# vira a sugestão de conta na tela do provedor (`login_hint`).
module EmailOauthAuthorization
  extend ActiveSupport::Concern

  included do
    before_action :exigir_chave_da_conta
    before_action :conferir_caixa_reconectada
  end

  private

  def email_oauth_provider
    raise NotImplementedError
  end

  def exigir_chave_da_conta
    return if ::EmailOauth::CredentialResolver.new(Current.account, email_oauth_provider).configured?

    render json: { error: 'sem_chave_da_conta' }, status: :unprocessable_entity
  end

  # #3794 — entrar de novo numa caixa que já existe pede integration_manage (conferir_caixa_reconectada), a mesma chave de
  # quem recebe o aviso da caixa parada; só o login de uma caixa nova pede inbox_manage. Antes, quem tinha só
  # integration_manage recebia o aviso e o botão, e o pedido voltava 401.
  def check_authorization
    super if caixa_reconectada.blank?
  end

  def conferir_caixa_reconectada
    return if params[:inbox_id].blank?

    check_permission_granted!('integration_manage')
    caixa_reconectada
  end

  def caixa_reconectada
    return if params[:inbox_id].blank?

    @caixa_reconectada ||= Current.account.inboxes.find(params[:inbox_id])
  end

  def state
    ::EmailOauth::Estado.gerar(account: Current.account, inbox: caixa_reconectada, email: params[:email],
                               return_to: state_purpose == 'onboarding' ? 'onboarding' : nil,
                               pode_trocar: Current.account_user&.permission_granted?('integration_manage'),
                               codigo: ::EmailOauth::Estado.lembrar(cookies))
  end

  def login_hint
    params[:email].presence || caixa_reconectada&.channel.try(:email)
  end
end
