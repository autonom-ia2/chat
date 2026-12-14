# frozen_string_literal: true

# #2246: a leitura feita no celular do negócio, na caixa do WhatsApp API (parâmetro do conector no PATCH da mensagem).
Rails.application.config.to_prepare do
  unless Api::V1::Accounts::Conversations::MessagesController <= Waha::LeituraNoCelular
    Api::V1::Accounts::Conversations::MessagesController.prepend(Waha::LeituraNoCelular)
  end
end
