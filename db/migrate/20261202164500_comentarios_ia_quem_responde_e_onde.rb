# #3306 — cuidar dos comentários: quem responde e onde.
#
# - `agent_id`: o agente que o dono escolheu para o post ou anúncio. Nulo: o agente que atende a caixa, como sempre foi.
# - `modes`: onde a IA responde, 'comment' (no próprio comentário) e 'private' (no privado). O cuidado que já existe fica
#   só com o privado e não muda de comportamento.
# - `public_answers_count`: quantas perguntas a IA respondeu no próprio comentário (a ação não guarda de que cuidado é).
# - `message` aceita nulo: quem só responde no comentário não tem mensagem do privado.
#
# Travas: as colunas são nulas ou têm padrão constante (o Postgres guarda no catálogo, sem reescrever a tabela). O índice
# entra CONCURRENTLY, fora de transação, e o inválido de uma tentativa que caiu no meio sai antes de criar de novo. A chave
# entra NOT VALID e é validada depois (a coluna nasce toda nula). Cada passo pode rodar de novo, no up e no down.
#
# O down pausa os cuidados que não usam o privado antes de tirar as colunas: o código de antes só sabe mandar o privado, e
# eles mandariam uma mensagem que o dono não pediu. `modes` sai por último, porque a pausa a lê.
class ComentariosIaQuemRespondeEOnde < ActiveRecord::Migration[7.2]
  disable_ddl_transaction!

  TABELA = :crm_meta_ads_comment_cares
  INDICE = 'index_crm_meta_ads_comment_cares_on_agent_id'.freeze

  def up
    add_column TABELA, :agent_id, :bigint, if_not_exists: true
    add_column TABELA, :modes, :jsonb, null: false, default: ['private'], if_not_exists: true
    add_column TABELA, :public_answers_count, :integer, null: false, default: 0, if_not_exists: true
    change_column_null TABELA, :message, true
    criar_o_indice
    add_foreign_key TABELA, :autonomia_agents, column: :agent_id, on_delete: :nullify, validate: false unless chave?
    validate_foreign_key TABELA, :autonomia_agents, column: :agent_id
  end

  def down
    pausar_quem_nao_usa_o_privado if column_exists?(TABELA, :modes)
    change_column_null TABELA, :message, false
    remove_foreign_key TABELA, :autonomia_agents, column: :agent_id if chave?
    remove_index TABELA, name: INDICE, algorithm: :concurrently, if_exists: true
    remove_column TABELA, :public_answers_count, if_exists: true
    remove_column TABELA, :agent_id, if_exists: true
    remove_column TABELA, :modes, if_exists: true
  end

  private

  def chave?
    foreign_key_exists?(TABELA, :autonomia_agents, column: :agent_id)
  end

  def criar_o_indice
    remove_index TABELA, name: INDICE, algorithm: :concurrently if index_exists?(TABELA, :agent_id, name: INDICE, valid: false)
    add_index TABELA, :agent_id, name: INDICE, algorithm: :concurrently, if_not_exists: true
  end

  # Só no down, e só nas linhas que o código de antes não sabe atender.
  def pausar_quem_nao_usa_o_privado
    safety_assured do
      execute(<<~SQL.squish)
        UPDATE crm_meta_ads_comment_cares SET status = 'paused', message = COALESCE(message, '')
        WHERE message IS NULL OR NOT (modes @> '["private"]'::jsonb)
      SQL
    end
  end
end
