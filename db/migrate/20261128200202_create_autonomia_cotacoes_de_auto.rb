# Agente contratado Seguro Auto Justos (#3273): a cotação de auto guardada por conversa, para a simulação, a escolha do
# plano e a proposta saírem do mesmo `quote_id`, com o preço e o plano que o cliente viu. Tabela nova e vazia: nenhuma
# trava em tabela que já existe, nenhum job enfileirado.
#
# `dados_pessoais` é text porque guarda o JSON cifrado (ActiveRecord::Encryption, com cabeçalho): CPF, placa/chassi,
# CEPs, nome/nascimento/sexo achados pelo CPF, condutor principal, e-mail e telefone. Nenhum dado pessoal fica nas
# colunas jsonb. `chave_do_pedido` é o HMAC do pedido canônico (idempotência da cotação); `opcoes`, as opções de cada
# cobertura que a Justos devolveu; `planos`, os planos com os preços anuais; `gravado`, o que foi gravado na Justos
# (PUT anual) e quantas vezes; `pdf`, o último PDF baixado; `proposta`, nula até a proposta sair.
#
# Chaves: conversa e agente em cascata; conta sem cascata, como as outras tabelas da conta: a exclusão da conta
# (Autonomia::ExclusaoDaConta) apaga as linhas antes do DELETE da conta. Os índices que começam por conversation_id
# cobrem a chave da conversa e servem a busca da última cotação ([conversation_id, id]) e a da mesma cotação pedida de
# novo ([conversation_id, chave_do_pedido]).
class CreateAutonomiaCotacoesDeAuto < ActiveRecord::Migration[7.2]
  def change
    create_table :autonomia_cotacoes_de_auto do |t|
      t.references :account, null: false, foreign_key: true, index: true
      t.references :conversation, null: false, index: false, foreign_key: { on_delete: :cascade }
      t.references :autonomia_agent, null: false, index: true,
                                     foreign_key: { to_table: :autonomia_agents, on_delete: :cascade }
      t.string :quote_id, null: false
      t.string :chave_do_pedido, null: false
      t.text :dados_pessoais
      t.jsonb :veiculo, null: false, default: {}
      t.jsonb :condicoes, null: false, default: {}
      t.jsonb :opcoes, null: false, default: {}
      t.jsonb :planos, null: false, default: []
      t.jsonb :gravado, null: false, default: {}
      t.jsonb :pdf, null: false, default: {}
      t.jsonb :proposta
      t.datetime :expira_em
      t.timestamps
    end
    indices_da_conversa
  end

  private

  # Chamado dentro de `change`: o `add_index` passa pelo gravador da migration e o rollback o desfaz.
  def indices_da_conversa
    add_index :autonomia_cotacoes_de_auto, %i[conversation_id id]
    add_index :autonomia_cotacoes_de_auto, %i[conversation_id chave_do_pedido], name: 'idx_autonomia_cotacoes_de_auto_pedido'
  end
end
