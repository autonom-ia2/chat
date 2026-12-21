# Portas de entrada do Direct do Instagram (#4012): as perguntas prontas, o link e a mensagem de quem vem de um anúncio.
# Tabela nova e vazia; nenhuma outra muda. As chaves estrangeiras travam a escrita em `accounts` e `inboxes` só enquanto
# são criadas. O que cada coluna guarda está em Instagram::Porta.
class CreateInstagramPortas < ActiveRecord::Migration[7.2]
  def change
    create_table :instagram_portas do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }
      t.references :inbox, null: false, foreign_key: { on_delete: :cascade }
      t.string :tipo, null: false
      t.boolean :ligada, null: false, default: false
      t.text :mensagem
      t.string :codigo
      t.string :arroba
      t.string :ad_id
      publicacao_das_perguntas(t)
      t.integer :chegadas_count, null: false, default: 0
      t.timestamps
      indices(t)
    end
  end

  private

  # Chamados dentro do create_table: o rollback apaga a tabela inteira.
  def publicacao_das_perguntas(tabela)
    tabela.jsonb :perguntas, null: false, default: []
    tabela.jsonb :sugestao, null: false, default: []
    tabela.jsonb :antes
    tabela.string :estado, null: false, default: 'rascunho'
    tabela.string :erro_codigo
    tabela.integer :tentativas, null: false, default: 0
    tabela.datetime :publicada_em
  end

  def indices(tabela)
    # Um conjunto de perguntas e um link por caixa; uma mensagem por anúncio.
    tabela.index [:inbox_id, :tipo], unique: true, where: 'ad_id IS NULL', name: 'idx_instagram_portas_da_caixa'
    tabela.index [:account_id, :ad_id], unique: true, where: 'ad_id IS NOT NULL', name: 'idx_instagram_portas_do_anuncio'
    tabela.index :codigo, unique: true
  end
end
