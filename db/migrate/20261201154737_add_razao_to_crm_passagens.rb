# #3299: o porquê de cada passagem (decisão do Rodrigo, 01/12: "só passa com motivo"). `razao`: a frase (o gatilho do funil
# atendido, a frase fixa do caminho do sistema ou a automação); `detalhes`: o que a sustenta (o texto do gatilho, a
# automação e a execução). Interno: banco e linha do tempo do card, nada vai ao cliente. Só acrescenta.
class AddRazaoToCrmPassagens < ActiveRecord::Migration[7.2]
  def change
    add_column :crm_passagens, :razao, :string, limit: 500
    add_column :crm_passagens, :detalhes, :jsonb, default: {}, null: false
  end
end
