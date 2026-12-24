# #4147 — no WhatsApp por QR Code o vínculo (contact_inboxes) não prende o número: a ficha guarda para onde a resposta vai, e isso muda
# quando a corretora troca o telefone dela. `numero` diz para qual número a confirmação vale (Carteira::NumeroDaConversa#chave). Nulo no
# WhatsApp oficial, em que o vínculo já é o número, e em tudo o que já existe.
# `consultada_em`: quando o agente mostrou seguro neste vínculo pela primeira vez (Carteira::CorteDoHistorico).
# Só aditiva: colunas nulas, sem valor padrão, que o código anterior não lê. Rollback: o `down` as tira.
class AddNumeroAndConsultadaEmToCarteiraConfirmacoes < ActiveRecord::Migration[8.0]
  def change
    change_table :carteira_confirmacoes, bulk: true do |t|
      t.string :numero
      t.datetime :consultada_em
    end
  end
end
