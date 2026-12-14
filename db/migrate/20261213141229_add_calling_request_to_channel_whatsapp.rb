# #3761 — o último pedido de ligações à Meta (liberado, recusado, sem resposta), com o motivo, quando e a próxima
# tentativa automática. Coluna própria, fora do provider_config: o job que pede de novo grava aqui sem regravar o
# provider_config, que guarda as credenciais da caixa. Tabela pequena (uma linha por caixa do WhatsApp) e default
# constante: o Postgres só muda o catálogo, sem reescrever a tabela.
class AddCallingRequestToChannelWhatsapp < ActiveRecord::Migration[7.2]
  def change
    add_column :channel_whatsapp, :calling_request, :jsonb, default: {}, null: false
  end
end
