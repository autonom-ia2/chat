# #3719 PR 2 (decisão 5): o aceite da cobrança de um agente e a parada dela. Uma linha por toque em "OK, quero continuar"
# ou em "Parar a cobrança": quem, quando, a conta, o agente, o plano (`autonomia_planos_de_agente.id`), o preço e as
# datas que a janela mostrou, a versão e o texto exato dela e de onde veio o toque. O estado atual é a última linha por
# (conta, agente). Sem updated_at: linha gravada não muda.
#
# Registro ligado a dinheiro, no desenho do consentimento de cobranças da Meta (`whatsapp_template_consents`):
# - sem chave estrangeira: conta, plano e usuário são bigint simples, com índice. Apagar qualquer um deles no Chatwoot
#   não apaga nem altera a linha (o preço e o nome de quem tocou ficam copiados nela);
# - o próprio Postgres recusa UPDATE, DELETE (por linha) e TRUNCATE. A trava é contra comando comum (do app ou de psql):
#   o dono da tabela ou um superusuário ainda conseguem `ALTER TABLE ... DISABLE TRIGGER`,
#   `SET session_replication_role = replica`, `DROP TRIGGER` ou `DROP TABLE`. Correção legítima = migration revisada que
#   desliga o gatilho, corrige e religa.
# Tabela nova, sem FK: nenhuma trava em tabela do Chatwoot.
# O gatilho vai para o schema.rb pelo dumper do hairtrigger (bloco `execute`), e o `db:schema:load` dos testes o recria.
class CreateAutonomiaAceitesDeAgente < ActiveRecord::Migration[7.2]
  FUNCAO = 'autonomia_aceites_de_agente_append_only'.freeze

  def up
    criar_tabela
    travar_no_banco
  end

  # Volta só com a tabela vazia: com linha gravada, apagar a tabela apagaria a prova do aceite. Aí a volta recusa, e o
  # caminho é outra migration, decidida com o Rodrigo.
  def down
    if select_value('SELECT EXISTS (SELECT 1 FROM autonomia_aceites_de_agente)')
      raise ActiveRecord::IrreversibleMigration, 'autonomia_aceites_de_agente tem registros guardados; a volta não apaga a tabela'
    end

    safety_assured do
      execute <<~SQL.squish
        DROP TRIGGER IF EXISTS #{FUNCAO}_truncate ON autonomia_aceites_de_agente;
        DROP TRIGGER IF EXISTS #{FUNCAO}_row ON autonomia_aceites_de_agente;
        DROP FUNCTION IF EXISTS #{FUNCAO}();
      SQL
    end
    drop_table :autonomia_aceites_de_agente
  end

  private

  def criar_tabela
    create_table :autonomia_aceites_de_agente do |t|
      t.bigint :account_id, null: false
      t.bigint :plano_id, null: false, index: { name: 'idx_autonomia_aceites_de_agente_plano' }
      t.bigint :user_id
      t.string :user_name
      t.string :agente, null: false
      t.string :acao, null: false
      t.string :de_onde, null: false
      t.integer :preco_mensal_centavos, null: false
      t.string :moeda, null: false
      t.date :cobra_desde
      t.date :atende_ate
      t.string :versao_aviso, null: false
      t.text :texto_aviso, null: false
      t.datetime :created_at, null: false
      t.index %i[account_id agente created_at], name: 'idx_autonomia_aceites_de_agente_conta_agente'
    end
  end

  # Os nomes dos gatilhos começam pelo nome da função: o dumper do hairtrigger ordena por nome, e a função precisa vir
  # antes dos gatilhos no schema.rb.
  # `safety_assured`: o strong_migrations não lê dentro do `execute`. Aqui é seguro: a tabela acabou de nascer, vazia e
  # sem ninguém lendo ou escrevendo nela, então criar a função e os gatilhos não trava nada.
  def travar_no_banco
    safety_assured do
      execute <<~SQL.squish
        CREATE FUNCTION #{FUNCAO}() RETURNS trigger LANGUAGE plpgsql AS $$
        BEGIN
          RAISE EXCEPTION 'autonomia_aceites_de_agente: registro append-only, % recusado', TG_OP;
        END;
        $$;
        CREATE TRIGGER #{FUNCAO}_row BEFORE UPDATE OR DELETE ON autonomia_aceites_de_agente
          FOR EACH ROW EXECUTE FUNCTION #{FUNCAO}();
        CREATE TRIGGER #{FUNCAO}_truncate BEFORE TRUNCATE ON autonomia_aceites_de_agente
          FOR EACH STATEMENT EXECUTE FUNCTION #{FUNCAO}();
      SQL
    end
  end
end
