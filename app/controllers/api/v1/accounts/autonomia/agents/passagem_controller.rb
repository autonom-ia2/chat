# "Quem ajuda quando {nome} não souber?" (#4229), na página do agente e no fim da criação.
#
# GET .../agents/:agent_id/passagem -> Autonomia::Agents::PassagemDoAgente#leitura
# PUT .../agents/:agent_id/passagem { user_id } -> a leitura de depois. Sem `user_id`, alguém da equipe. `manter`: o agente de
# IA que já recebe em parte dos canais passa a receber nos outros também.
# 422 quando a conversa não chegaria a ninguém (o canal ficou sem gente nesse meio tempo): nada muda.
class Api::V1::Accounts::Autonomia::Agents::PassagemController < Api::V1::Accounts::Autonomia::BaseController
  before_action :fetch_agent

  def show
    render json: passagem.leitura
  end

  def update
    raise Pundit::NotAuthorizedError unless passagem.pode_escolher?

    escolha = ::Crm::Entrega::EscolherQuemRecebe.new(agente: @agent, inboxes: passagem.inboxes, user: Current.user, pessoa: pessoa,
                                                     agente_de_ia: (passagem.agente_de_ia if ActiveModel::Type::Boolean.new.cast(params[:manter])))
    return render_unprocessable(I18n.t('crm.quem_recebe.nao_chega')) unless escolha.perform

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
