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
      # #3793: quantas caixas da conta já entraram com esta chave. Chave salva e nunca usada pede uma conferida antes do
      # login, e trocar a chave só avisa das outras caixas quando há alguma.
      caixas_com_a_chave: caixas_com_a_chave(creds[:client_id]),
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

  # As caixas OAuth deste provedor que entraram com a chave. As conectadas antes de a caixa guardar a chave
  # (sem oauth_client_id) contam como da chave atual: o app global está vazio, então só a chave da conta as conectou.
  def caixas_com_a_chave(client_id)
    return 0 if client_id.blank?

    Channel::Email.where(account_id: Current.account.id, provider: provider)
                  .where("provider_config ->> 'access_token' IS NOT NULL")
                  .where("COALESCE(provider_config ->> 'oauth_client_id', :id) = :id", id: client_id)
                  .count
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
