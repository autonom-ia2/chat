# #4147 — no WhatsApp por QR Code o vínculo (contact_inboxes) não prende o número: a ficha guarda para onde a resposta vai, e isso muda
# quando a corretora troca o telefone dela. `numero` diz para qual número a confirmação vale (Carteira::NumeroDaConversa#chave). Nulo no
# WhatsApp oficial, em que o vínculo já é o número, e em tudo o que já existe.
# Só aditiva: coluna nula, sem valor padrão, que o código anterior não lê. Rollback: o `down` a tira.
class AddNumeroToCarteiraConfirmacoes < ActiveRecord::Migration[8.0]
  def change
    add_column :carteira_confirmacoes, :numero, :string
  end
end
