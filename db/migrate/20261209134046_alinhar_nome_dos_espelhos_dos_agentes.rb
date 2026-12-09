# #3534 — até o Agent#renomear_espelhos, renomear o agente não chegava ao espelho (AgentBot) dos vínculos, e a bolha, a
# lista e o rodapé da conversa continuavam com o nome antigo. Alinha os espelhos já desatualizados. Só espelho
# (outgoing_url NULL): bot de webhook nunca é tocado. Idempotente: só grava onde o nome difere.
class AlinharNomeDosEspelhosDosAgentes < ActiveRecord::Migration[7.1]
  def up
    # Seguro: um UPDATE só de dados, sem DDL, nas poucas linhas de espelho com nome diferente (trava só essas linhas).
    safety_assured do
      execute <<~SQL.squish
        UPDATE agent_bots
        SET name = autonomia_agents.name, updated_at = NOW()
        FROM autonomia_agent_inboxes
        JOIN autonomia_agents ON autonomia_agents.id = autonomia_agent_inboxes.autonomia_agent_id
        WHERE agent_bots.id = autonomia_agent_inboxes.agent_bot_id
          AND agent_bots.outgoing_url IS NULL
          AND agent_bots.name IS DISTINCT FROM autonomia_agents.name
      SQL
    end
  end

  def down; end
end
