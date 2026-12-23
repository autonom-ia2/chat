# A conversa por voz com o Guia da Plataforma (#4086): uma linha por sessão aberta na OpenAI.
#
# Quem cobra e encerra é o servidor, nunca o número que o navegador manda: a aba pode fechar, a bateria acabar ou a rede
# cair. `batimento_em` diz até quando o navegador esteve lá, e a varredura encerra a que ficou sem batimento.
# `origem_da_chave` diz qual credencial abriu a sessão (a da conta ou a da plataforma), nunca a credencial: a pessoa pode
# ligar a chave dela no meio da conversa, e a sessão só se encerra com a que a abriu.
# Nenhum áudio nem texto fica aqui: o que foi dito vira turno da conversa escrita.
class CreateAutonomiaGuideVoiceSessions < ActiveRecord::Migration[7.2]
  # Escrito na forma em que o Postgres devolve o predicado, para o schema.rb e o banco das migrations ficarem iguais.
  ABERTA = "((status)::text = 'aberta'::text)".freeze
  POR_ENCERRAR = "((status)::text <> 'encerrada'::text)".freeze

  def change
    create_table :autonomia_guide_voice_sessions do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }
      t.references :user, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :conversation, foreign_key: { to_table: :autonomia_guide_conversations, on_delete: :nullify }
      t.string :sessao_id, null: false
      t.string :modelo, null: false
      t.string :origem_da_chave, null: false
      t.string :status, null: false, default: 'aberta'
      t.string :motivo
      t.integer :segundos, null: false, default: 0
      t.decimal :custo, precision: 12, scale: 6, null: false, default: 0
      t.datetime :batimento_em, null: false
      t.datetime :encerrada_em
      t.timestamps
    end
    add_index :autonomia_guide_voice_sessions, :sessao_id, unique: true
    # Uma conversa por voz por pessoa, em qualquer conta: a nova assume o lugar da antiga.
    add_index :autonomia_guide_voice_sessions, :user_id, unique: true, where: ABERTA, name: 'idx_autonomia_guide_voice_sessions_uma_aberta'
    # A varredura procura, entre as que ainda não fecharam na OpenAI, a que ficou sem batimento.
    add_index :autonomia_guide_voice_sessions, :batimento_em, where: POR_ENCERRAR, name: 'idx_autonomia_guide_voice_sessions_batimento'
  end
end
