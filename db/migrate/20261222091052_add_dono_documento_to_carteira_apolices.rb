# #4030: o CPF (ou o CNPJ) do dono, no próprio seguro. A ficha não serve para dizer de quem é o seguro: quando duas são
# juntadas, os seguros passam para a que fica e o documento da outra é apagado. Quem mostrar o seguro ao cliente compara
# com esta coluna.
#
# - Na forma de comparação e cifrado como `relacionamentos_documentos.valor` (Carteira::DonoDoSeguro). Texto sem limite: o
#   valor cifrado é bem maior que o número.
# - Nula para todo seguro que já existe, e nada é preenchido aqui: nulo é "não se sabe de quem é".
# - Sem índice: é lida sempre a partir do seguro.
#
# Travas: coluna anulável e sem padrão, só metadado no PostgreSQL. Rollback: o `down` tira a coluna.
class AddDonoDocumentoToCarteiraApolices < ActiveRecord::Migration[7.2]
  disable_ddl_transaction!

  def change
    add_column :carteira_apolices, :dono_documento, :string, if_not_exists: true
  end
end
