# Agente contratado Seguro Garantia (#3967): a cotação guardada por conversa e a emissão dela. Tabela nova e vazia: nenhuma
# trava em tabela que já existe, nenhum job enfileirado.
#
# `dados_pessoais` é text porque guarda o JSON cifrado (ActiveRecord::Encryption): o que a emissão devolve à Akad. Nenhum dado
# pessoal fica nas colunas jsonb. `chave_do_pedido` é o HMAC do pedido (o mesmo pedido não cota de novo). `chave_da_garantia` é
# o HMAC do que faz duas cotações serem a MESMA garantia (empresa, quem pede, modalidade e processo).
#
# A TRAVA CONTRA EMISSÃO DUPLA é o índice único parcial: na conta, só uma cotação da mesma garantia pode ter `emissao_estado`.
# Quem decide é o banco, mesmo com duas chamadas no mesmo instante, em conversas diferentes.
#
# Chaves: conversa e agente em cascata; conta sem cascata, como as outras tabelas da conta (`Autonomia::ExclusaoDaConta`).
class CreateAutonomiaCotacoesDeGarantia < ActiveRecord::Migration[7.2]
  def change
    create_table :autonomia_cotacoes_de_garantia do |t|
      t.references :account, null: false, foreign_key: true, index: true
      t.references :conversation, null: false, index: false, foreign_key: { on_delete: :cascade }
      t.references :autonomia_agent, null: false, index: true,
                                     foreign_key: { to_table: :autonomia_agents, on_delete: :cascade }
      t.string :chave_do_pedido, null: false
      t.string :chave_da_garantia, null: false
      t.text :dados_pessoais
      t.jsonb :cotacao, null: false, default: {}
      t.string :emissao_estado
      t.datetime :emissao_em
      t.jsonb :emissao, null: false, default: {}
      t.datetime :expira_em
      t.timestamps
    end
    indices
  end

  private

  # Chamado dentro de `change`: o `add_index` passa pelo gravador da migration e o rollback o desfaz.
  def indices
    add_index :autonomia_cotacoes_de_garantia, %i[conversation_id id]
    add_index :autonomia_cotacoes_de_garantia, %i[conversation_id chave_do_pedido], name: 'idx_autonomia_cotacoes_de_garantia_pedido'
    add_index :autonomia_cotacoes_de_garantia, %i[account_id chave_da_garantia],
              unique: true, where: 'emissao_estado IS NOT NULL', name: 'idx_autonomia_cotacoes_de_garantia_uma_emissao'
  end
end
