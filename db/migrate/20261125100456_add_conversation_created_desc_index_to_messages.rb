class AddConversationCreatedDescIndexToMessages < ActiveRecord::Migration[8.0]
  disable_ddl_transaction!

  def up
    # Reads a conversation's messages newest first, so finding its latest message stops after the first rows.
    # Chatwoot Cloud already has this index, so the migration skips it there (a valid index with this name is kept).
    criar_valido :messages, [:conversation_id, :account_id, :created_at],
                 name: 'index_messages_on_conv_account_created_desc', order: { created_at: :desc }
  end

  def down
    com_espera_longa { remove_index :messages, name: 'index_messages_on_conv_account_created_desc', algorithm: :concurrently, if_exists: true }
  end

  private

  # Fork (upgrade 4.20.3, #3617): o índice é criado CONCURRENTLY, que espera as transações abertas e, numa tabela grande,
  # passa dos 14 s do statement_timeout do database.yml e dos 5 s do lock_timeout do strong_migrations. Caindo no meio,
  # ficaria um índice inválido que o nome daria por pronto. Por isso: inválido é apagado e refeito; só durante o CREATE/DROP
  # o lock_timeout sobe para 15 min e o statement_timeout fica zerado (como no #2414), e os dois voltam no ensure.
  def criar_valido(tabela, colunas, name:, **opcoes)
    nome = name
    return if valido?(nome) == true

    com_espera_longa do
      remove_index tabela, name: nome, algorithm: :concurrently if valido?(nome) == false
      add_index tabela, colunas, name: nome, algorithm: :concurrently, **opcoes
    end
    raise "#3617: o índice #{nome} foi criado, mas ficou inválido" unless valido?(nome) == true
  end

  def com_espera_longa
    anteriores = { 'lock_timeout' => select_value('SHOW lock_timeout'), 'statement_timeout' => select_value('SHOW statement_timeout') }
    safety_assured { execute "SET lock_timeout = '15min'; SET statement_timeout = 0" }
    yield
  ensure
    anteriores&.each { |nome, valor| safety_assured { execute "SET #{nome} = #{connection.quote(valor)}" } }
  end

  # true = existe e é válido; false = existe e é inválido; nil = não existe.
  def valido?(nome)
    select_value("SELECT i.indisvalid FROM pg_index i JOIN pg_class c ON c.oid = i.indexrelid WHERE c.relname = #{connection.quote(nome)}")
  end
end
