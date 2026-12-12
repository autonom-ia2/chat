class Api::V1::Accounts::Autonomia::Insurance::BaseController < Api::V1::Accounts::BaseController
  before_action :ensure_feature_enabled
  before_action -> { check_module_permission!('insurance') }

  private

  # Gate do menu/rotas: a página abre (`pagina?`, #3719 PR 3c). Conta OFF = 404 (recurso invisível). Suspensa: só lê.
  def ensure_feature_enabled
    return if pedido_liberado?

    render json: { error: 'autonomia.insurance.disabled' }, status: :not_found
  end

  def connection
    @connection ||= ::Autonomia::Insurance::Connection.for_account(Current.account).find_or_initialize_by(provider: provider_param)
  end

  def provider_param
    params.fetch(:provider, 'agger')
  end

  # A Cotação suspensa abre a página para ler (dizer o que aconteceu), mas não grava: criar o agente, conectar ou aceitar
  # com ela suspensa começaria os dias grátis, ou a cobrança, de um agente que não pode cotar (#3719 PR 3c).
  def pedido_liberado?
    config = ::Autonomia::Insurance::Config
    config.pagina?(Current.account) && (request.get? || !config.bloqueada?(Current.account))
  end
end
