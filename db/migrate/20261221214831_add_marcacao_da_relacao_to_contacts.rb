# Quem marcou "Este contato é", e quando (#4009). A data preenchida quer dizer que uma pessoa já respondeu, mesmo que tenha
# deixado "Interessado": é ela que impede a pergunta "é alguém próximo de você?" de aparecer duas vezes.
#
# Vazias para todo contato que já existe: de quem foi marcado antes, não se sabe quando nem por quem.
# - Colunas anuláveis e sem default: só metadado no PostgreSQL, sem reescrever `contacts`, que é grande. Fora da transação,
#   para o StrongMigrations poder tentar de novo quando a trava não sai em 5 s; o if_not_exists deixa rodar outra vez.
# - Sem chave para `users`: criá-la travaria as duas tabelas, e apagar uma pessoa passaria a varrer `contacts` mais uma vez.
#   Quem lê o autor trata o que já saiu da conta como "não se sabe quem".
# - Sem índice: as duas são lidas sempre a partir do contato aberto.
class AddMarcacaoDaRelacaoToContacts < ActiveRecord::Migration[7.2]
  disable_ddl_transaction!

  def change
    add_column :contacts, :relacao_marcada_em, :datetime, if_not_exists: true
    add_column :contacts, :relacao_marcada_por_id, :bigint, if_not_exists: true
  end
end
