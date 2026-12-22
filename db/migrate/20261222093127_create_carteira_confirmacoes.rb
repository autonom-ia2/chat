# #4030 — o cliente que confirmou quem é, pelo número de onde escreve. Uma linha por vínculo (contact_inboxes: o número na
# caixa), não por ficha: juntar duas fichas leva os números das duas para a mesma pessoa, e a confirmação de um não vale
# para o outro.
# - `documento`: o CPF confirmado, na forma de comparação (cifrado quando a instalação tem as chaves). Nulo: ainda não.
# - `confirmada_em` e `usada_em`: quando confirmou e a última vez em que a confirmação valeu.
# - `erros` e `errou_em`: as tentativas que não bateram e quando começou a conta delas.
# Chaves: a da conta sem cascata, como as outras tabelas do fork (Autonomia::ExclusaoDaConta apaga antes da conta); a do
# vínculo em cascata, porque sem o número a confirmação não existe. O índice único serve à cascata.
# Só aditiva: tabela nova, vazia, que o código anterior não conhece. Rollback: o `down` a derruba.
class CreateCarteiraConfirmacoes < ActiveRecord::Migration[8.0]
  def change
    create_table :carteira_confirmacoes do |t|
      t.references :account, null: false, foreign_key: true
      t.references :contact_inbox, null: false, foreign_key: { on_delete: :cascade }, index: { unique: true }
      t.string :documento
      t.datetime :confirmada_em
      t.datetime :usada_em
      t.integer :erros, null: false, default: 0
      t.datetime :errou_em
      t.timestamps
    end
  end
end
