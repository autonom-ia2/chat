# Agente contratado Seguro Garantia (#3967): a cotação guardada por conversa e a emissão dela. Duas tabelas novas e vazias,
# nenhum job enfileirado. As chaves estrangeiras travam a escrita em `accounts`, `conversations` e `autonomia_agents` só
# enquanto são criadas, como nas outras tabelas dos contratados.
#
# `autonomia_cotacoes_de_garantia`: `dados_pessoais` é text porque guarda o JSON cifrado (ActiveRecord::Encryption): o que a
# emissão devolve à Akad. Nenhum dado pessoal fica em `cotacao`. `chave_do_pedido` é o HMAC do pedido (o mesmo pedido não cota
# de novo). `chave_da_garantia` é o HMAC do que faz duas cotações serem a MESMA garantia. Some com a conversa ou o agente.
#
# `autonomia_emissoes_de_garantia`: A TRAVA CONTRA EMISSÃO DUPLA é o índice único (conta, `chave_da_garantia`): quem decide é o
# banco, mesmo com duas chamadas no mesmo instante, em conversas diferentes. Fica em tabela própria, sem dado pessoal, porque
# precisa sobreviver à conversa: apagar a conversa não desfaz a apólice, e sem o registro o mesmo cliente emitiria de novo e o
# certificado se perderia. `proposta` é o que acha a emissão no portal da Akad. Só sai com a conta (`Autonomia::ExclusaoDaConta`).
class CreateAutonomiaCotacoesDeGarantia < ActiveRecord::Migration[7.2]
  def change
    criar_cotacoes
    criar_emissoes
  end

  private

  # Chamados dentro de `change`: passam pelo gravador da migration e o rollback os desfaz.
  def criar_cotacoes
    create_table :autonomia_cotacoes_de_garantia do |t|
      t.references :account, null: false, foreign_key: true, index: true
      t.references :conversation, null: false, index: false, foreign_key: { on_delete: :cascade }
      t.references :autonomia_agent, null: false, index: true,
                                     foreign_key: { to_table: :autonomia_agents, on_delete: :cascade }
      t.string :chave_do_pedido, null: false
      t.string :chave_da_garantia, null: false
      t.text :dados_pessoais
      t.jsonb :cotacao, null: false, default: {}
      t.datetime :expira_em
      t.timestamps
    end
    add_index :autonomia_cotacoes_de_garantia, %i[conversation_id id]
    add_index :autonomia_cotacoes_de_garantia, %i[conversation_id chave_do_pedido], name: 'idx_autonomia_cotacoes_de_garantia_pedido'
  end

  def criar_emissoes
    create_table :autonomia_emissoes_de_garantia do |t|
      t.references :account, null: false, index: false, foreign_key: true
      t.references :conversation, index: true, foreign_key: { on_delete: :nullify }
      t.references :cotacao, index: true, foreign_key: { to_table: :autonomia_cotacoes_de_garantia, on_delete: :nullify }
      t.string :chave_da_garantia, null: false
      t.string :estado, null: false
      t.string :tentativa, null: false
      t.datetime :tentada_em, null: false
      t.integer :parcelas, null: false
      t.jsonb :proposta, null: false, default: {}
      t.string :certificado
      t.string :erro
      t.timestamps
    end
    add_index :autonomia_emissoes_de_garantia, %i[account_id chave_da_garantia], unique: true, name: 'idx_autonomia_emissoes_de_garantia_unica'
  end
end
