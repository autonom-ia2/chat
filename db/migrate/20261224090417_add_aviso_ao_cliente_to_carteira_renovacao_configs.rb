# #4143: o lembrete da renovação que sai para o cliente 30, 15 e 7 dias antes do fim do seguro.
# - `aviso_ligado_em`: desde quando a conta manda o lembrete. Nula: desligado, como toda conta começa. A data também diz
#   quais lembretes já tinham passado quando a conta ligou, e esses não saem atrasados.
# - `aviso_inbox_id`: o WhatsApp por onde ele sai. Coluna própria, e não a `inbox_id` da cotação: aquela só aceita o
#   WhatsApp oficial, e o lembrete sai também pelo que se conecta com o celular.
#
# Chave: `aviso_inbox_id` → inboxes com SET NULL. Apagar a caixa não desliga o lembrete: ele passa a sair por outra.
#
# Travas: os dois ADD COLUMN são de coluna nula, sem reescrever a tabela. O índice entra CONCURRENTLY, fora de transação, e
# a chave entra NOT VALID e é validada depois. Só aditiva: o código anterior não conhece as colunas. Pode rodar de novo.
#
# Rollback: o `down` tira a chave, o índice e as duas colunas. Quem tinha ligado precisa ligar de novo.
class AddAvisoAoClienteToCarteiraRenovacaoConfigs < ActiveRecord::Migration[7.2]
  disable_ddl_transaction!

  TABELA = :carteira_renovacao_configs
  INDICE = 'index_carteira_renovacao_configs_on_aviso_inbox_id'.freeze

  def up
    add_column TABELA, :aviso_ligado_em, :datetime, if_not_exists: true
    add_column TABELA, :aviso_inbox_id, :bigint, if_not_exists: true
    remove_index TABELA, name: INDICE, algorithm: :concurrently if index_exists?(TABELA, :aviso_inbox_id, name: INDICE, valid: false)
    add_index TABELA, :aviso_inbox_id, name: INDICE, algorithm: :concurrently, if_not_exists: true
    unless foreign_key_exists?(TABELA, column: :aviso_inbox_id)
      add_foreign_key TABELA, :inboxes, column: :aviso_inbox_id, on_delete: :nullify, validate: false
    end
    validate_foreign_key TABELA, column: :aviso_inbox_id
  end

  def down
    remove_foreign_key TABELA, column: :aviso_inbox_id, if_exists: true
    remove_index TABELA, name: INDICE, algorithm: :concurrently, if_exists: true
    remove_column TABELA, :aviso_inbox_id, if_exists: true
    remove_column TABELA, :aviso_ligado_em, if_exists: true
  end
end
