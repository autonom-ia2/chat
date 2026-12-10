class Api::V1::Accounts::CallsController < Api::V1::Accounts::EnterpriseAccountsController
  def index
    result = CallFinder.new(Current.user, Current.account, params).perform
    @calls = result[:calls]
    @calls_count = result[:count]
    @agentes_ia = agentes_ia
  end

  private

  # #3606 (P4): o nome da agente de IA de cada ligação que ela atendeu, numa consulta só para a página inteira.
  def agentes_ia
    ids = @calls.filter_map { |call| call.meta.to_h[Waha::Ligacoes::Ia::Atendimento::MARCA] }.uniq
    return {} if ids.empty?

    Autonomia::Agents::Agent.where(account_id: Current.account.id, id: ids).pluck(:id, :name).to_h
  end
end
