# O espelho de cada vínculo do agente com uma caixa: o AgentBot (outgoing_url NULL) que o InboxConnector e as Areas criam
# e que é o remetente das respostas e o `ai_assignee` da conversa. Ele segue o agente:
# - #1035 — quando o agente DEIXA de atender (pausa, desliga) as conversas que estavam com ele voltam para a equipe e o
#   espelho da caixa fica inativo (conversa nova nasce sem bot); quando VOLTA a atender, o espelho é reativado. Antes,
#   pausar deixava a conversa com o bot, que não responde, e a distribuição automática a pulava. Dentro da transação do
#   save: se falhar, a pausa não grava.
# - #3534 — o espelho nasce com CÓPIA do nome, e a bolha, a lista e o rodapé da conversa leem dele. Renomear leva o nome
#   novo a todos os espelhos, inclusive dos vínculos arquivados (podem ser reativados).
# - Excluir também devolve as conversas (o after_destroy do AgentInbox só apaga o espelho).
module Autonomia::Agents::Espelhos
  extend ActiveSupport::Concern

  included do
    after_update :sync_mirror_bots, if: :operating_changed?
    after_update :renomear_espelhos, if: :saved_change_to_name?
    # prepend: roda antes do dependent: :destroy de agent_inboxes.
    before_destroy :release_bot_conversations, prepend: true
  end

  private

  def operating_changed?
    return false unless saved_change_to_enabled? || saved_change_to_status?

    was_enabled = attribute_before_last_save(:enabled)
    was_active = attribute_before_last_save(:status).to_s == 'active'
    (was_enabled && was_active) != operating?
  end

  # Também chamado à mão pela parada automática (OndeTrabalhar#parar_se_sem_onde_trabalhar!), que grava sem callback.
  def sync_mirror_bots
    agent_inboxes.kept.find_each { |agent_inbox| agent_inbox.sync_mirror!(operating: operating?) }
  end

  # Só espelho (outgoing_url NULL), a mesma guarda do AgentInbox#cleanup_mirror_bot: bot de webhook nunca é tocado.
  def renomear_espelhos
    AgentBot.where(id: agent_inboxes.select(:agent_bot_id), outgoing_url: nil).find_each { |bot| bot.update!(name: name) }
  end

  # #1433: sendo porta, as áreas da caixa ficam (a caixa passa a ser só de pessoas); saem só as conversas dele.
  def release_bot_conversations
    agent_inboxes.kept.find_each(&:release_bot_conversations!)
  end
end
