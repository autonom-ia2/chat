class Api::V1::Accounts::Microsoft::AuthorizationsController < Api::V1::Accounts::OauthAuthorizationController
  include MicrosoftConcern
  include EmailOauthAuthorization

  def create
    return render json: { success: true, url: aprovacao_url } if params[:aprovacao].present?

    redirect_url = microsoft_client.auth_code.authorize_url(
      {
        redirect_uri: "#{base_url}/microsoft/callback",
        scope: scope,
        state: state,
        # Force the Microsoft account picker so an already-signed-in account does not
        # silently authorize and re-bind to an existing inbox in the new-inbox flow.
        prompt: 'select_account',
        login_hint: login_hint
      }.compact
    )
    if redirect_url
      render json: { success: true, url: redirect_url }
    else
      render json: { success: false }, status: :unprocessable_entity
    end
  end

  private

  # #3793 (PR 5): o link da aprovação do administrador, para a empresa toda, com o e-mail e a agenda. Aprovar não conecta
  # a caixa: a volta leva à tela de conectar, e a pessoa entra com o e-mail dos clientes.
  def aprovacao_url
    creds = ::EmailOauth::CredentialResolver.new(Current.account, 'microsoft').credentials
    query = { client_id: creds[:client_id], scope: escopos_da_aprovacao, redirect_uri: "#{base_url}/microsoft/callback", state: state }
    "#{::EmailOauth::MicrosoftTenant::BASE_URL}/#{tenant_da_aprovacao(creds)}/v2.0/adminconsent?#{query.to_query}"
  end

  # A aprovação é de uma empresa: sem o tenant na chave, 'organizations' (o 'common' inclui conta pessoal e é recusado).
  def tenant_da_aprovacao(creds)
    tenant = ::EmailOauth::MicrosoftTenant.resolve(creds)
    tenant == ::EmailOauth::MicrosoftTenant::DEFAULT_TENANT ? 'organizations' : tenant
  end

  # Só os escopos de recurso: os de login (openid, offline_access) não pedem aprovação.
  def escopos_da_aprovacao
    scope.split.select { |escopo| escopo.start_with?('https://') }.join(' ')
  end

  def email_oauth_provider
    'microsoft'
  end
end
