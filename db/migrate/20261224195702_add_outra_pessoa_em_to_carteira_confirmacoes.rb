# #4147 — quando outro CPF é confirmado no mesmo vínculo, a conversa que já existia até `outra_pessoa_em` pode ter o seguro de quem confirmou
# antes, e a cópia dela por e-mail não sai (Carteira::CopiaPorEmail).
# Só aditiva: coluna nula, sem valor padrão, que o código anterior não lê. Rollback: o `down` a tira.
class AddOutraPessoaEmToCarteiraConfirmacoes < ActiveRecord::Migration[8.0]
  def change
    add_column :carteira_confirmacoes, :outra_pessoa_em, :datetime
  end
end
