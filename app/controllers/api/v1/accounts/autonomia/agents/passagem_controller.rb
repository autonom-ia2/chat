# "Quem ajuda quando {nome} não souber?" (#4229), na página do agente e no fim da criação.
#
# GET .../agents/:agent_id/passagem -> Autonomia::Agents::PassagemDoAgente#leitura
# PUT .../agents/:agent_id/passagem { user_id } -> a leitura de depois. Sem `user_id`, alguém da equipe.
class Api::V1::Accounts::Autonomia::Agents::PassagemController < Api::V1::Accounts::Autonomia::BaseController
  before_action :fetch_agent

  def show
    render json: passagem.leitura
  end

  def update
    raise Pundit::NotAuthorizedError unless passagem.pode_escolher?

    ::Crm::Entrega::EscolherQuemRecebe.new(account: Current.account, inboxes: passagem.inboxes, user: Current.user, pessoa: pessoa).perform
    render json: nova_passagem.leitura
  end

  private

  def fetch_agent
    @agent = agents_scope.find(params[:agent_id])
  end

  def passagem
    @passagem ||= nova_passagem
  end

  def nova_passagem
    ::Autonomia::Agents::PassagemDoAgente.new(agent: @agent, contexto: pundit_user)
  end

  def pessoa
    return if params[:user_id].blank?

    passagem.pessoas.find { |user| user.id == params[:user_id].to_i } || raise(ActiveRecord::RecordNotFound)
  end
end
