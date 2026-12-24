# #4145 — o link de "Meus seguros": a página em que o segurado vê os seguros dele. Uma linha por link mandado.
# - `publico`: o pedaço do endereço que acha o link. Sozinho não abre nada;
# - `segredo_digest`: o resumo do segredo que vai depois do "#" do endereço. O segredo não é guardado;
# - `expira_em`, `cancelado_em`: até quando vale, e quando a corretora cancelou;
# - `enviado_em`: a plataforma mandou. Nulo: a mensagem foi aberta no WhatsApp de quem atende;
# - `aberto_em`: a última vez que o segurado viu os seguros;
# - `erros`, `errou_em`, `erros_no_total`: as respostas que não bateram;
# - `codigo_digest`, `codigo_expira_em`, `codigo_mensagem_id`: o pedido de link novo que ele faz pelo WhatsApp, e a última
#   mensagem já atendida.
# Chaves: a da conta sem cascata, como as outras tabelas do fork (Autonomia::ExclusaoDaConta apaga antes); a da pessoa em
# cascata; a da caixa e a de quem mandou só anulam.
# Só aditiva: tabela nova, vazia, que o código anterior não conhece. Rollback: o `down` a derruba.
class CreateCarteiraLinksDosSeguros < ActiveRecord::Migration[8.0]
  def change
    create_table :carteira_links_dos_seguros do |t|
      t.references :account, null: false, foreign_key: true
      t.references :contact, null: false, foreign_key: { on_delete: :cascade }
      t.references :inbox, foreign_key: { on_delete: :nullify }
      t.references :user, foreign_key: { on_delete: :nullify }
      t.string :publico, null: false, index: { unique: true }
      t.string :segredo_digest, null: false
      t.datetime :expira_em, null: false
      t.datetime :cancelado_em
      t.datetime :enviado_em
      t.datetime :aberto_em
      t.integer :erros, null: false, default: 0
      t.integer :erros_no_total, null: false, default: 0
      t.datetime :errou_em
      t.string :codigo_digest, index: { unique: true }
      t.datetime :codigo_expira_em
      t.bigint :codigo_mensagem_id
      t.timestamps
    end
  end
end
