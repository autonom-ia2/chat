# O lembrete de vencimento do seguro garantia (#3991, PR 4): `vence_em` é o último dia da garantia, tirado da cotação na emissão,
# porque a cotação some com a conversa; `lembrete`, o que aconteceu com o aviso daquela data (`EmissaoDeGarantia`). As emissões que
# já existem ganham a data da cotação delas. A tabela tem poucas linhas (a Garantia está ligada numa conta só).
class AddLembreteToAutonomiaEmissoesDeGarantia < ActiveRecord::Migration[7.2]
  def up
    add_column :autonomia_emissoes_de_garantia, :vence_em, :date
    add_column :autonomia_emissoes_de_garantia, :lembrete, :jsonb, null: false, default: {}
    add_index :autonomia_emissoes_de_garantia, :vence_em, where: "estado = 'emitida'", name: 'idx_autonomia_emissoes_de_garantia_vencimento'

    execute <<~SQL.squish
      UPDATE autonomia_emissoes_de_garantia emissao
      SET vence_em = CAST(NULLIF(cotacao.cotacao -> 'garantia' ->> 'fim', '') AS date)
      FROM autonomia_cotacoes_de_garantia cotacao
      WHERE cotacao.id = emissao.cotacao_id AND emissao.vence_em IS NULL
    SQL
  end

  def down
    remove_index :autonomia_emissoes_de_garantia, name: 'idx_autonomia_emissoes_de_garantia_vencimento'
    remove_column :autonomia_emissoes_de_garantia, :lembrete
    remove_column :autonomia_emissoes_de_garantia, :vence_em
  end
end
