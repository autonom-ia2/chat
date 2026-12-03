# #3326 — uma linha por período de conexão do WhatsApp de uma caixa WAHA: quando foi vista conectada, quando caiu, quando
# voltou e quem reconectou. Tabela nova e vazia; nenhuma outra muda.
class CreateWahaConexoes < ActiveRecord::Migration[7.2]
  def change
    create_table :waha_conexoes do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }
      t.references :inbox, null: false, foreign_key: { on_delete: :cascade }, index: false
      # A última conferência em que a caixa estava conectada. Vazia: nunca foi vista conectada.
      t.datetime :conectada_em
      # A primeira conferência em que estava fora, e a segunda seguida (a partir daí é queda).
      t.datetime :caiu_em
      t.datetime :confirmada_em
      # A reserva do aviso e do lembrete, para cada um sair uma vez só.
      t.datetime :avisada_em
      t.datetime :lembrada_em
      # O fim da queda. Fecha a linha e abre outra.
      t.datetime :voltou_em
      # Enquanto um membro da caixa reconecta, o conector fica desligado até o número do celular ser conferido.
      t.datetime :conector_desligado_em
      t.references :reconectada_por, foreign_key: { to_table: :users, on_delete: :nullify }, index: false
      t.timestamps
      t.index [:inbox_id, :caiu_em]
      t.index :inbox_id, unique: true, where: 'voltou_em IS NULL', name: 'index_waha_conexoes_on_inbox_id_aberta'
      t.index :reconectada_por_id, where: 'reconectada_por_id IS NOT NULL', name: 'index_waha_conexoes_on_reconectada_por_id'
    end
  end
end
