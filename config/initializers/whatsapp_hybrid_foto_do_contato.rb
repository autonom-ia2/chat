# frozen_string_literal: true

# #1934 — foto de perfil do contato pela sessão WAHA da caixa híbrida. Ver WhatsappHybrid::FotoDoContato.
# #3677 — a mesma busca na caixa WAHA. Ver Waha::FotoDoContato.
Rails.application.config.to_prepare do
  [WhatsappHybrid::FotoDoContato, Waha::FotoDoContato].each do |busca|
    Message.after_commit busca, on: :create if Message._commit_callbacks.none? { |callback| callback.filter == busca }
  end
end
