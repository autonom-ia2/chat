# Agente contratado Seguro Auto Justos (#3273): a comissão que a corretora escolhe para as cotações da Justos, em pontos
# percentuais. Nula = o padrão do fornecedor (`Seguradoras::Fornecedores.comissao`); a Universal não tem comissão e fica
# sempre nula. Tabela pequena (um acesso por agente contratado) e coluna nula sem default: sem reescrita nem trava longa.
class AddComissaoPercentualToAutonomiaAcessosDaSeguradora < ActiveRecord::Migration[7.2]
  def change
    add_column :autonomia_acessos_da_seguradora, :comissao_percentual, :integer, limit: 2, null: true
  end
end
