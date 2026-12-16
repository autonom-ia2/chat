# O "sim" do cliente antes da emissão do seguro garantia (#3967): a mensagem, quando, o preço e a parcela aceitos. Fica na linha da
# emissão porque ela sobrevive à conversa. Sem dado pessoal. Coluna nova numa tabela nova e vazia.
class AddAceiteToAutonomiaEmissoesDeGarantia < ActiveRecord::Migration[7.2]
  def change
    add_column :autonomia_emissoes_de_garantia, :aceite, :jsonb, null: false, default: {}
  end
end
