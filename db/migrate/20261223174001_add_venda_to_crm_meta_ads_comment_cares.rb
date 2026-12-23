# #4010 — vender na conversa: o que a dona vende, no cuidado do post ou do anúncio.
#
# - `sells_text`: o que ela escreveu, como escreveu.
# - `sells_excerpts`: os trechos de preço e de link desse texto, copiados letra por letra.
# - `selling_since`: vendendo desde quando. Nulo: este cuidado não vende.
#
# Só aditiva: colunas nulas, e uma com padrão constante, que o Postgres guarda no catálogo sem reescrever a tabela. Ninguém
# lê nem grava aqui ainda.
class AddVendaToCrmMetaAdsCommentCares < ActiveRecord::Migration[8.0]
  def change
    add_column :crm_meta_ads_comment_cares, :sells_text, :text
    add_column :crm_meta_ads_comment_cares, :sells_excerpts, :jsonb, null: false, default: []
    add_column :crm_meta_ads_comment_cares, :selling_since, :datetime
  end
end
