# A entrega da apólice e dos boletos do seguro garantia (#3967), que a Akad gera depois de emitir: `entregas` é a mensagem de cada
# PDF que já saiu; `conferida_em`, a última consulta à Akad; `avisada_em`, a nota à equipe quando algo não saiu em um dia;
# `concluida_em`, tudo entregue. Colunas novas numa tabela nova e vazia.
class AddEntregaToAutonomiaEmissoesDeGarantia < ActiveRecord::Migration[7.2]
  def change
    add_column :autonomia_emissoes_de_garantia, :entregas, :jsonb, null: false, default: {}
    add_column :autonomia_emissoes_de_garantia, :conferida_em, :datetime
    add_column :autonomia_emissoes_de_garantia, :avisada_em, :datetime
    add_column :autonomia_emissoes_de_garantia, :concluida_em, :datetime
  end
end
