# #4030 — as coberturas e as franquias lidas do PDF guardado no seguro, para o agente responder "cobre vidro?" pelo que
# está escrito na apólice (Carteira::Coberturas).
# - `coberturas`: a lista lida. Nula: ainda não foi lida. Vazia: o PDF foi lido e não dá para tirar cobertura dele.
# - `coberturas_do_pdf`: o arquivo (active_storage_blobs.id) de que a leitura é. PDF trocado ou tirado: ela não vale mais.
#   Sem chave estrangeira de propósito: é só comparação, e o arquivo pode ser apagado antes.
# - `coberturas_pedidas_em`: quando a leitura foi pedida, para a que se perdeu ser pedida de novo.
# Só aditiva: três colunas nulas, sem padrão e sem índice. É metadado no Postgres, com trava de instante. Rollback: o `down`.
class AddCoberturasToCarteiraApolices < ActiveRecord::Migration[8.0]
  def change
    change_table :carteira_apolices, bulk: true do |t|
      t.jsonb :coberturas
      t.bigint :coberturas_do_pdf
      t.datetime :coberturas_pedidas_em
    end
  end
end
