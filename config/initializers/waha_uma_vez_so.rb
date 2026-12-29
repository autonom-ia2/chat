# frozen_string_literal: true

# #4259: a mensagem do WhatsApp que o conector manda duas vezes com o mesmo id entra uma vez só
# (app/services/waha/uma_vez_so.rb).
Rails.application.config.to_prepare do
  Messages::MessageBuilder.prepend(Waha::UmaVezSo) unless Messages::MessageBuilder <= Waha::UmaVezSo
end
