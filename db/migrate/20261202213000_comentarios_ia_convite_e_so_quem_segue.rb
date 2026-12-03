# #3306 — cuidar dos comentários: como o privado do Instagram chega a quem comentou.
#
# - `delivery`: 'direct' (entrega sem falar em seguir), 'invite' (entrega e convida a seguir) ou 'followers' (só entrega a
#   quem segue). O cuidado que já existe fica em 'direct': nada muda nele.
# - `invite_text`: o convite, nas palavras do dono. `path_texts`: os textos e os nomes dos botões do caminho de quem ainda
#   não segue, como a tela mostrou.
# - `crm_meta_ads_comment_paths`: em que ponto do caminho "só quem segue" cada pessoa está. Uma linha por comentário; o
#   botão do privado leva o id dela, assinado.
#
# Travas: colunas com padrão constante (o Postgres guarda no catálogo, sem reescrever a tabela) e uma tabela nova. Nada é
# enfileirado. Cada passo pode rodar de novo, no up e no down.
#
# O down pausa quem só entrega a quem segue antes de tirar as colunas: o código de antes entregaria a todo mundo.
class ComentariosIaConviteESoQuemSegue < ActiveRecord::Migration[7.2]
  CUIDADOS = :crm_meta_ads_comment_cares
  CAMINHOS = :crm_meta_ads_comment_paths

  def up
    add_column CUIDADOS, :delivery, :string, null: false, default: 'direct', if_not_exists: true
    add_column CUIDADOS, :invite_text, :text, if_not_exists: true
    add_column CUIDADOS, :path_texts, :jsonb, null: false, default: {}, if_not_exists: true
    criar_caminhos unless table_exists?(CAMINHOS)
  end

  def down
    pausar_so_quem_segue if column_exists?(CUIDADOS, :delivery)
    drop_table CAMINHOS, if_exists: true
    remove_column CUIDADOS, :path_texts, if_exists: true
    remove_column CUIDADOS, :invite_text, if_exists: true
    remove_column CUIDADOS, :delivery, if_exists: true
  end

  private

  def criar_caminhos # rubocop:disable Metrics/MethodLength -- uma tabela, uma coluna por linha
    create_table CAMINHOS do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :care, null: false, foreign_key: { to_table: CUIDADOS, on_delete: :cascade }
      t.references :inbox, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :conversation, foreign_key: { on_delete: :nullify }
      t.string :comment_id, null: false
      # Quem recebeu, no id do Direct (o que a Meta devolve ao aceitar o privado).
      t.string :person_id
      t.datetime :asked_at
      # A Meta não aceitou o botão: a pessoa foi convidada a responder, e qualquer resposta vale como o toque.
      t.boolean :without_button, null: false, default: false
      t.datetime :tapped_at
      t.datetime :not_following_at
      t.datetime :reminded_at
      t.datetime :followed_at
      t.datetime :file_sent_at
      t.datetime :received_at
      t.datetime :failed_at
      # Um toque por vez: desde quando ele é atendido, e por qual job.
      t.datetime :working_at
      t.string :working_by
      # A Meta está sendo chamada agora: se o processo morrer aqui, a mensagem pode ter saído.
      t.datetime :sending_at
      t.timestamps
      t.index [:account_id, :comment_id], unique: true, name: 'idx_crm_meta_ads_comment_paths_once'
      t.index [:inbox_id, :person_id], name: 'idx_crm_meta_ads_comment_paths_person'
    end
  end

  # Só no down, e só nas linhas que o código de antes não sabe atender.
  def pausar_so_quem_segue
    safety_assured { execute("UPDATE crm_meta_ads_comment_cares SET status = 'paused' WHERE delivery = 'followers'") }
  end
end
