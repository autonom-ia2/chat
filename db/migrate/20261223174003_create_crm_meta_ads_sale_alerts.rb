# #4010 — vender na conversa: quais avisos cada pessoa da equipe quer receber, em cada conta. Sem linha, valem os três
# ligados (Crm::MetaAdsSaleAlert).
#
# `phone` e `no_phone_at` são do aviso por WhatsApp, que vem depois: entram já para não haver outra migration.
#
# Tabela nova e vazia. As chaves travam a escrita em `accounts` e `users` só enquanto são criadas. Em cascata: o número da
# pessoa não sobra quando ela ou a conta sai (quem só sai da conta é tratado no AccountUser).
class CreateCrmMetaAdsSaleAlerts < ActiveRecord::Migration[8.0]
  def change
    create_table :crm_meta_ads_sale_alerts do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :user, null: false, foreign_key: { on_delete: :cascade }
      t.boolean :wants, null: false, default: true
      t.boolean :price, null: false, default: true
      t.boolean :direct_stopped, null: false, default: true
      t.string :phone
      t.datetime :no_phone_at
      t.timestamps
      t.index [:account_id, :user_id], unique: true, name: 'idx_crm_meta_ads_sale_alerts_once'
    end
  end
end
