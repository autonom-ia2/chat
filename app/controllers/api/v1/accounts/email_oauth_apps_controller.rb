# Cadastro POR CONTA das credenciais do app OAuth de e-mail (Azure/Google).
# Administrador ou integration_manage (#2027). O secret nunca é devolvido ao cliente (só se está configurado).
class Api::V1::Accounts::EmailOauthAppsController < Api::V1::Accounts::BaseController
  before_action -> { check_permission_granted!('integration_manage') }
  before_action :validate_provider

  def show
    resolver = ::EmailOauth::CredentialResolver.new(Current.account, provider)
    creds = resolver.credentials
    app = account_app

    render json: {
      provider: provider,
      configured: resolver.configured?,
      source: creds[:source],
      **uso_da_chave(creds[:client_id], app),
      client_id: app&.client_id,
      redirect_uri: app&.redirect_uri,
      tenant_id: app&.tenant_id,
      segredo_vence_em: app&.segredo_vence_em_data&.iso8601,
      segredo_vence_estimado: app&.segredo_vence_estimado? || false,
      callback_url: "#{base_url}/#{provider}/callback"
    }
  end

  def update
    app = Current.account.email_oauth_apps.find_or_initialize_by(provider: provider)
    app.assign_attributes(permitted_params)
    app.save!

    render json: { provider: provider, configured: true }
  rescue ActiveRecord::RecordInvalid => e
    render json: { error: e.record.errors.full_messages.join(', ') }, status: :unprocessable_entity
  end

  def destroy
    account_app&.destroy
    head :ok
  end

  private

  def provider
    params[:provider].to_s
  end

  def account_app
    @account_app ||= Current.account.email_oauth_apps.find_by(provider: provider)
  end

  # #3793: as caixas da conta que já entraram com esta chave. Chave salva e nunca usada pede uma conferida antes do
  # login, e trocar a chave diz quais caixas param de receber.
  def uso_da_chave(client_id, app)
    caixas = AccountEmailOauthApp.caixas_da_chave(Current.account, provider, client_id)
    {
      caixas_com_a_chave: caixas.count,
      nomes_das_caixas: AccountEmailOauthApp.nomes_das_caixas(caixas),
      chave_salva_em: app&.updated_at&.to_date&.iso8601
    }
  end

  def validate_provider
    return if AccountEmailOauthApp::PROVIDERS.include?(provider)

    render json: { error: 'invalid_provider' }, status: :unprocessable_entity
  end

  def ensure_admin
    raise Pundit::NotAuthorizedError unless Current.account_user&.administrator?
  end

  def permitted_params
    params.permit(:client_id, :client_secret, :redirect_uri, :tenant_id, :segredo_vence_em, :segredo_vence_estimado)
  end

  def base_url
    ENV.fetch('FRONTEND_URL', 'http://localhost:3000')
  end
end
