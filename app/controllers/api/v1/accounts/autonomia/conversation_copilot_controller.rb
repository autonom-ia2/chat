# Agent-facing copilot for a live conversation (V1). NOT admin-only (any agent who
# can view the conversation may use it) — so it does NOT inherit the admin-gated
# Autonomia::BaseController. Gated by the KANBAN key ("kanban on => copilot") plus an
# ENV kill-switch, so it stays inert until the customer has the kanban feature.
class Api::V1::Accounts::Autonomia::ConversationCopilotController < Api::V1::Accounts::BaseController
  include DeferInteractiveAi
  include LimiteDoCopiloto

  before_action :ensure_copilot_enabled
  before_action :set_conversation
  # #1872: cada pedido chama a IA paga da conta; limite por pessoa (LimiteDoCopiloto).
  before_action :limitar_copiloto!, only: :create
  before_action :limitar_pergunta_nova!, only: :chat

  def create
    defer_interactive_ai('copilot_run', {
                           conversation_id: @conversation.id, task: params[:task], draft: params[:draft],
                           tone: params[:tone], instruction: params[:instruction]
                         })
  end

  # V2.3 — INTERNAL/BOTH agents of the account, usable as team copilots in the chat widget.
  # Lightweight inline json (id/name/actuation/description/avatar_url) — does NOT reuse _agent.json.jbuilder
  # so instruction/scaffold/config never leak through this agent-facing, non-admin endpoint.
  def agents
    # Fora os de sistema (Guia) e os ajudantes de outro agente (tema 14): `Agent.copilotos_da_equipe`.
    agents = ::Autonomia::Agents::Agent.kept.where(account: Current.account).copilotos_da_equipe.with_attached_avatar.order(:name)

    render json: {
      agents: agents.map do |agent|
        { id: agent.id, name: agent.name, actuation: agent.actuation, description: agent.agent_type, avatar_url: agent.avatar_url }
      end
    }
  end

  # V2.3 — chat turn against the selected internal/both agent, grounded on its knowledge with the
  # live conversation transcript fed as untrusted context. Best-effort: never 500s.
  def chat
    return aceitar_pedido(@ja_pedido) if @ja_pedido

    defer_interactive_ai('copilot_chat', {
                           conversation_id: @conversation.id, agent_id: params[:agent_id],
                           message: params[:message], history: params.permit(history: [:role, :content])[:history] || [],
                           arquivos: params.permit(arquivos: [])[:arquivos] || []
                         }, tela: pedido_da_tela)
  end

  private

  # A mensagem com o id que a tela sorteou para ela (#4189). Sem id, ou com um fora do formato: um envio comum.
  def pedido_da_tela
    @pedido_da_tela ||= ActiveRecord::Type.lookup(:uuid, adapter: :postgresql).cast(params[:pedido_id].to_s)&.then do |id|
      ::Crm::Ai::PedidoDaTela.new(id, account_user: Current.account_user, operation: 'copilot_chat', conversation_id: @conversation.id,
                                      integration_token_id: current_integration_token&.id) do
        ::Autonomia::Agents::Copilot.tempo_maximo(::Autonomia::Agents::Agent.find_by(account: Current.account, id: params[:agent_id]))
      end
    end
  end

  # A mensagem repetida recebe o pedido que já existe: não chama a IA, e não conta no limite.
  def limitar_pergunta_nova!
    @ja_pedido = pedido_da_tela&.atual
    limitar_copiloto! unless @ja_pedido
  end

  def ensure_copilot_enabled
    # Secure-by-default: BE default matches the FE (dashboard_controller exposes
    # crmCopilotEnabled defaulting false) so "env unset" = fully off on both sides,
    # never UI-hidden-but-endpoint-callable. Prod sets CRM_COPILOT_ENABLED=true.
    enabled = ::Crm::Config.enabled? &&
              ::Autonomia::Agents::Config.enabled?(Current.account) && # respeita o kill-switch master da Autonomia
              ActiveModel::Type::Boolean.new.cast(ENV.fetch('CRM_COPILOT_ENABLED', false))
    head :not_found unless enabled
  end

  # Chatwoot identifies conversations by per-account display_id; show? enforces that
  # the agent may actually view this conversation (admin / assigned / inbox member).
  # On top of that, the CRM `assigned_only` visibility applies (same pattern as
  # Crm::CardsController#authorize_crm_conversation!): an inbox member who is not the
  # assignee/participant must not feed the transcript to the LLM. ensure_copilot_enabled
  # already guarantees the CRM is on, so accounts without CRM never reach this filter.
  def set_conversation
    @conversation = Current.account.conversations.find_by!(display_id: params[:conversation_id])
    authorize @conversation, :show?
    ::Crm::Conversations::AccessAuthorizer.new(
      account: Current.account,
      user: Current.user,
      account_user: Current.account_user
    ).authorize!(@conversation)
  end
end
