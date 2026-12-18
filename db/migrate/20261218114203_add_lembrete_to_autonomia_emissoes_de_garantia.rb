# O lembrete de vencimento do seguro garantia (#3991, PR 4): `vence_em` é o último dia da garantia, tirado da cotação na emissão,
# porque a cotação some com a conversa; `lembrete`, o que aconteceu com o aviso daquela data (`EmissaoDeGarantia`). As emissões que
# já existem ganham a data da cotação delas na varredura diária (`VarreduraDosVencimentosJob`), que pega também as feitas durante a
# subida. Sem índice: a tabela tem poucas linhas (a Garantia está ligada numa conta só).
class AddLembreteToAutonomiaEmissoesDeGarantia < ActiveRecord::Migration[7.2]
  def up
    add_column :autonomia_emissoes_de_garantia, :vence_em, :date
    add_column :autonomia_emissoes_de_garantia, :lembrete, :jsonb, null: false, default: {}
  end

  def down
    remove_column :autonomia_emissoes_de_garantia, :lembrete
    remove_column :autonomia_emissoes_de_garantia, :vence_em
  end
end
