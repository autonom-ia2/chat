# #3306 — cuidar dos comentários: quem responde e onde.
#
# - `agent_id`: o agente que o dono escolheu para o post ou anúncio. Nulo: o agente que atende a caixa, como sempre foi.
# - `modes`: onde a IA responde, 'comment' (no próprio comentário) e 'private' (no privado). O cuidado que já existe fica
#   só com o privado e não muda de comportamento.
# - `public_answers_count`: quantas perguntas a IA respondeu no próprio comentário (a ação não guarda de que cuidado é).
# - `message` aceita nulo: quem só responde no comentário não tem mensagem do privado.
#
# O down pausa os cuidados que não usam o privado antes de tirar as colunas: o código de antes só sabe mandar o privado, e
# eles mandariam uma mensagem que o dono não pediu.
class ComentariosIaQuemRespondeEOnde < ActiveRecord::Migration[7.2]
  def up
    add_column :crm_meta_ads_comment_cares, :agent_id, :bigint
    add_column :crm_meta_ads_comment_cares, :modes, :jsonb, null: false, default: ['private']
    add_column :crm_meta_ads_comment_cares, :public_answers_count, :integer, null: false, default: 0
    change_column_null :crm_meta_ads_comment_cares, :message, true
    add_index :crm_meta_ads_comment_cares, :agent_id
    add_foreign_key :crm_meta_ads_comment_cares, :autonomia_agents, column: :agent_id, on_delete: :nullify
  end

  def down
    execute(<<~SQL.squish)
      UPDATE crm_meta_ads_comment_cares SET status = 'paused', message = COALESCE(message, '')
      WHERE message IS NULL OR NOT (modes @> '["private"]'::jsonb)
    SQL
    remove_foreign_key :crm_meta_ads_comment_cares, :autonomia_agents, column: :agent_id
    remove_column :crm_meta_ads_comment_cares, :public_answers_count
    remove_column :crm_meta_ads_comment_cares, :modes
    remove_column :crm_meta_ads_comment_cares, :agent_id
    change_column_null :crm_meta_ads_comment_cares, :message, false
  end
end
