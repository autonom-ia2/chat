# #4030 — as coberturas e as franquias lidas do PDF guardado no seguro, para o agente responder "cobre vidro?" pelo que
# está escrito na apólice (Carteira::Coberturas).
# - `coberturas`: o que foi lido, `{ linhas: [...], incompleta: true }`. Nula: ainda não foi lido. Sem linhas: não dá para
#   tirar cobertura deste PDF.
# - `coberturas_do_pdf`: o arquivo (active_storage_blobs.id) de que a leitura é. PDF trocado ou tirado: ela não vale mais.
#   Sem chave estrangeira de propósito: é só comparação, e o arquivo pode ser apagado antes.
# - `coberturas_pedidas_em` e `coberturas_falhas`: quando a leitura deste PDF foi pedida e quantas vezes ela falhou depois de
#   poder ter sido cobrada, para a que se perdeu ser pedida de novo sem pagar a mesma falha todo dia.
# Só aditiva: quatro colunas nulas, sem padrão e sem índice. É metadado no Postgres, com trava de instante. Rollback: o `down`.
class AddCoberturasToCarteiraApolices < ActiveRecord::Migration[8.0]
  COLUNAS = { coberturas: :jsonb, coberturas_do_pdf: :bigint, coberturas_pedidas_em: :datetime,
              coberturas_falhas: :integer }.freeze

  # Uma por vez: o strong_migrations não enxerga dentro do change_table em lote.
  def up
    COLUNAS.each { |coluna, tipo| add_column :carteira_apolices, coluna, tipo, if_not_exists: true }
  end

  def down
    COLUNAS.each_key { |coluna| remove_column :carteira_apolices, coluna, if_exists: true }
  end
end
