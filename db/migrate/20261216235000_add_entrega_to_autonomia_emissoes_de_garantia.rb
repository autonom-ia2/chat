# A entrega da apólice e dos boletos do seguro garantia (#3967), que a Akad gera depois de emitir: `entregas` é a mensagem de cada
# PDF que já saiu; `conferida_em`, a última consulta à Akad; `avisada_em`, a nota à equipe quando algo não saiu em um dia;
# `concluida_em`, tudo entregue. Colunas novas numa tabela nova e vazia.
class AddEntregaToAutonomiaEmissoesDeGarantia < ActiveRecord::Migration[7.2]
  def change
    change_table :autonomia_emissoes_de_garantia, bulk: true do |t|
      t.jsonb :entregas, null: false, default: {}
      t.datetime :conferida_em
      t.datetime :avisada_em
      t.datetime :concluida_em
    end
  end
end
