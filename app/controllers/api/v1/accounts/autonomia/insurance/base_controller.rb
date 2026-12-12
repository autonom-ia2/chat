class Api::V1::Accounts::Autonomia::Insurance::BaseController < Api::V1::Accounts::BaseController
  before_action :ensure_feature_enabled
  before_action -> { check_module_permission!('insurance') }

  private

  # Gate do menu/rotas: a página abre (`pagina?`, inclusive suspensa, #3719 PR 3c). Conta OFF = 404 (recurso invisível).
  def ensure_feature_enabled
    return if ::Autonomia::Insurance::Config.pagina?(Current.account)

    render json: { error: 'autonomia.insurance.disabled' }, status: :not_found
  end

  def connection
    @connection ||= ::Autonomia::Insurance::Connection.for_account(Current.account).find_or_initialize_by(provider: provider_param)
  end

  def provider_param
    params.fetch(:provider, 'agger')
  end
end
