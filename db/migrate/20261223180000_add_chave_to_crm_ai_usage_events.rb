# De quem é a chave que pagou cada uso de IA (#4085): 'conta' ou 'plataforma'. Nula e sem padrão: não reescreve a tabela, e
# o que já estava gravado fica vazio. Tabela quente: com lock_timeout de 5 s a migration falha rápido atrás de uma
# transação longa, em vez de segurar a fila, e o deploy aborta limpo (rodar de novo depois).
class AddChaveToCrmAiUsageEvents < ActiveRecord::Migration[7.2]
  def up
    execute "SET LOCAL lock_timeout = '5s'"
    add_column :crm_ai_usage_events, :chave, :string
  end

  def down
    execute "SET LOCAL lock_timeout = '5s'"
    remove_column :crm_ai_usage_events, :chave
  end
end
