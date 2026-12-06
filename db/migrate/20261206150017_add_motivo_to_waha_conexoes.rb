# #3419 — por que a caixa WAHA caiu, quando o motor diz: o WhatsApp bloqueou o número (até quando e por quê) ou a conexão parou por um
# problema do nosso lado. E quando quem gerencia escolheu atender com outro número. Quatro colunas novas, todas anuláveis, sem
# padrão e sem índice: nada é reescrito, e o código de antes ignora as colunas.
class AddMotivoToWahaConexoes < ActiveRecord::Migration[7.2]
  def change
    change_table :waha_conexoes, bulk: true do |t|
      t.string :motivo
      t.datetime :motivo_ate
      t.string :motivo_causa
      t.datetime :outro_numero_em
    end
  end
end
