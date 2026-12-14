# O PLANO DE CADA AGENTE COBRADO NA CONTA (#3719, decisão 1): uma linha por conta e agente (o Agente de Cotação e os
# contratados do catálogo), com o preço e os dias grátis GRAVADOS no momento em que a conta começa (não mudam mais: um
# preço novo da instalação só vale para quem ainda não começou), quando os dias grátis começaram (nulo até o agente
# existir), a liberação sem cobrança e de onde a linha veio.
#
# O aceite e a parada da cobrança NÃO moram aqui: vão num registro à parte, só de inserção (PR 2), que aponta para
# `id` desta linha. O plano é o estado; o registro é a prova.
#
# Tabela nova: os índices nascem dentro do create_table, sem concurrently. Apagar a conta apaga os planos dela (o
# registro do aceite, protegido, fica no PR 2).
class CreateAutonomiaPlanosDeAgente < ActiveRecord::Migration[7.2]
  def change
    create_table :autonomia_planos_de_agente do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.string :agente, null: false
      t.integer :preco_mensal_centavos, null: false
      t.string :moeda, null: false
      t.integer :dias_gratis, null: false
      t.datetime :gratis_desde
      t.boolean :liberado, null: false, default: false
      t.datetime :liberado_em
      t.string :origem, null: false
      t.timestamps
      t.index [:account_id, :agente], unique: true, name: 'idx_autonomia_planos_de_agente_conta_agente'
      t.index [:agente, :liberado], name: 'idx_autonomia_planos_de_agente_agente_liberado'
      t.check_constraint 'preco_mensal_centavos >= 0', name: 'chk_autonomia_planos_de_agente_preco'
      t.check_constraint 'dias_gratis >= 0', name: 'chk_autonomia_planos_de_agente_dias'
      t.check_constraint 'liberado = (liberado_em IS NOT NULL)', name: 'chk_autonomia_planos_de_agente_liberado_em'
    end
  end
end
