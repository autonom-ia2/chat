# #3363 — a conversa que uma pessoa fixou no topo da lista dela. Tabela nova e vazia; nenhuma outra muda.
class CreateConversasFixadas < ActiveRecord::Migration[7.2]
  def change
    create_table :conversas_fixadas do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :user, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :conversation, null: false, foreign_key: { on_delete: :cascade }
      t.datetime :created_at, null: false
      t.index [:account_id, :user_id]
      t.index [:user_id, :conversation_id], unique: true
    end
  end
end
