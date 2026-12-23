# #4010 — vender na conversa: em que ponto da venda está cada conversa que nasceu de um comentário. O que cada coluna guarda
# está em Crm::MetaAdsCommentSale.
#
# Chaves em cascata: o WhatsApp que a pessoa deixou não sobra quando a conversa, o cuidado ou a conta sai. As mensagens
# ficam sem chave, para não travar `messages`: a linha já sai com a conversa delas.
#
# Tabela nova e vazia, em migration própria: as chaves travam a escrita em `accounts` e `conversations` só enquanto são
# criadas, sem segurar as tabelas das outras duas migrations da venda.
class CreateCrmMetaAdsCommentSales < ActiveRecord::Migration[8.0]
  def change
    create_table :crm_meta_ads_comment_sales do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }
      t.references :care, null: false, foreign_key: { to_table: :crm_meta_ads_comment_cares, on_delete: :cascade }, index: false
      t.references :conversation, null: false, foreign_key: { on_delete: :cascade }
      momentos(t)
      t.bigint :wants_message_id
      t.bigint :price_message_id
      t.string :phone
      t.string :best_time
      t.timestamps
      t.index [:care_id, :conversation_id], unique: true, name: 'idx_crm_meta_ads_comment_sales_once'
    end
  end

  private

  # Chamado dentro do create_table: o rollback apaga a tabela inteira.
  def momentos(tabela)
    %i[offered_at declined_at wants_at price_asked_at alerted_at asked_phone_again_at contacted_at].each { |coluna| tabela.datetime coluna }
  end
end
