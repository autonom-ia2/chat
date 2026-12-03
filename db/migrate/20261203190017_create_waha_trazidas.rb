# #3326 — um pedido de trazer para o painel as conversas do período em que o WhatsApp da caixa ficou desconectado. Tabela nova
# e vazia; nenhuma outra muda.
class CreateWahaTrazidas < ActiveRecord::Migration[7.2]
  def change # rubocop:disable Metrics/MethodLength, Metrics/AbcSize
    create_table :waha_trazidas do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }
      t.references :inbox, null: false, foreign_key: { on_delete: :cascade }
      # Quem pediu.
      t.references :user, foreign_key: { on_delete: :nullify }, index: false
      t.integer :situacao, null: false, default: 0
      t.datetime :periodo_inicio, null: false
      t.datetime :periodo_fim, null: false
      t.boolean :com_grupos, null: false, default: false
      # Antes disso, o histórico do celular ainda está chegando ao motor.
      t.datetime :comecar_em, null: false
      # A última vez que começou, e o último sinal de quem está trabalhando: o conector entregando, ou o painel arrumando.
      t.datetime :comecou_em
      t.datetime :ultimo_sinal_em
      t.datetime :terminou_em
      # Até onde chegou, para continuar dali.
      t.datetime :chegou_em
      t.text :chegou_id
      t.integer :trazidas, null: false, default: 0
      t.integer :ja_existiam, null: false, default: 0
      t.integer :falharam, null: false, default: 0
      t.integer :sem_arquivo, null: false, default: 0
      t.integer :sem_resposta, null: false, default: 0
      # Como terminou de ler. A situação só muda depois de arrumar as conversas.
      t.string :desfecho
      t.string :erro
      # Como cada conversa estava antes, e como ficou (Waha::Trazidas::Arrumar).
      t.jsonb :conversas, null: false, default: {}
      t.timestamps
      # Uma por vez na instalação inteira, e uma ativa por caixa.
      t.index :situacao, unique: true, where: 'situacao = 1', name: 'index_waha_trazidas_uma_por_vez'
      t.index :inbox_id, unique: true, where: 'situacao IN (0, 1)', name: 'index_waha_trazidas_on_inbox_id_ativa'
    end
    add_index :waha_trazidas, :user_id, where: 'user_id IS NOT NULL'
  end
end
