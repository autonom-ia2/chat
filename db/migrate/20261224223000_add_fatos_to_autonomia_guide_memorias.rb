# O que o Guia sabe da empresa (#4082): nome, cidade, o que vende. Um fato é uma anotação da empresa com estas colunas:
#
# - `chave`: qual é o fato. Nula nas anotações livres, que são todas as de hoje;
# - `fonte`: de onde veio, 'cnpj', 'site' ou 'pessoa';
# - `conferida_em`: quando foi lido da fonte pública pela última vez.
#
# O índice único deixa um só de cada fato por conta. Não toca nas anotações: sem `chave`, ficam fora dele.
#
# Travas: colunas nulas ou com padrão constante não reescrevem a tabela. O índice entra CONCURRENTLY, fora de transação, e o
# inválido de uma tentativa que caiu no meio sai antes de criar de novo. Cada passo pode rodar de novo.
class AddFatosToAutonomiaGuideMemorias < ActiveRecord::Migration[8.0]
  disable_ddl_transaction!

  TABELA = :autonomia_guide_memorias
  INDICE = 'index_autonomia_guide_memorias_on_fato'.freeze
  COLUNAS = [:account_id, :chave].freeze

  def up
    add_column TABELA, :chave, :string, limit: 40, if_not_exists: true
    add_column TABELA, :fonte, :string, limit: 20, null: false, default: 'pessoa', if_not_exists: true
    add_column TABELA, :conferida_em, :datetime, if_not_exists: true
    remove_index TABELA, name: INDICE, algorithm: :concurrently if index_exists?(TABELA, COLUNAS, name: INDICE, valid: false)
    add_index TABELA, COLUNAS, unique: true, name: INDICE, algorithm: :concurrently, if_not_exists: true,
                               where: 'user_id IS NULL AND chave IS NOT NULL'
  end

  def down
    remove_index TABELA, name: INDICE, algorithm: :concurrently, if_exists: true
    remove_column TABELA, :conferida_em, if_exists: true
    remove_column TABELA, :fonte, if_exists: true
    remove_column TABELA, :chave, if_exists: true
  end
end
