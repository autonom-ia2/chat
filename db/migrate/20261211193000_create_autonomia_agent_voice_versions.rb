# #3729 — a versão de voz preparada da instrução de cada agente (PR 2 da arquitetura da instrução de voz). Uma linha por
# agente e por hash da instrução: o texto que a voz do GPT-Live leria e o relatório da preparação, sem nada de cliente.
# Separada do `config` do agente, para ficar fora do versionamento dele (AgentVersioning) e guardar a auditoria.
#
# Tabela nova e vazia; nenhuma outra muda. As travas de valor (estágio e situação) são da tabela vazia, sem varredura.
class CreateAutonomiaAgentVoiceVersions < ActiveRecord::Migration[7.2]
  def change
    create_table :autonomia_agent_voice_versions do |t|
      t.references :autonomia_agent, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :account, null: false, foreign_key: { on_delete: :cascade }
      # sha256 da instrução do dono, do modelo e da versão do preparo (Voz::Preparo.hash_de).
      t.string :source_hash, null: false
      t.string :estagio, null: false
      t.string :status, null: false
      # A versão de voz; nil quando a preparação foi recusada antes de montá-la.
      t.text :texto
      # Tentativas, juiz, tabelas que saíram, tokens e o motivo da recusa. Nunca texto de cliente.
      t.jsonb :relatorio, null: false, default: {}
      t.string :modelo, null: false
      t.timestamps
      t.index [:autonomia_agent_id, :source_hash], unique: true, name: 'idx_autonomia_voice_versions_agent_hash'
      # Em texto (::text), não em varchar: assim o Postgres guarda a regra numa forma que o schema.rb recarrega igual.
      t.check_constraint "estagio::text IN ('e0'::text, 'e1'::text)", name: 'autonomia_voice_versions_estagio'
      t.check_constraint "status::text IN ('valida'::text, 'invalida'::text)", name: 'autonomia_voice_versions_status'
    end
  end
end
