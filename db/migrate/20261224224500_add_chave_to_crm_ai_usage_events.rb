# De quem é a chave que pagou cada uso de IA (#4085): 'conta' ou 'plataforma'. O que já estava gravado fica vazio.
#
# Travas: coluna anulável e sem padrão, só metadado no PostgreSQL. A tabela é quente: o strong_migrations já espera no
# máximo 5 s pela trava e tenta de novo. O rollback tira a coluna.
class AddChaveToCrmAiUsageEvents < ActiveRecord::Migration[7.2]
  disable_ddl_transaction!

  def change
    add_column :crm_ai_usage_events, :chave, :string, if_not_exists: true
  end
end
