# frozen_string_literal: true

# #3330 — o nome do contato nas caixas WAHA: nunca o código interno do WhatsApp (Waha::NomeNaCriacao) e trocado quando o
# WhatsApp informa o nome (Waha::NomeDoContato).
Rails.application.config.to_prepare do
  ContactInboxWithContactBuilder.prepend(Waha::NomeNaCriacao) unless ContactInboxWithContactBuilder <= Waha::NomeNaCriacao

  registrado = Message._commit_callbacks.any? { |callback| callback.filter == Waha::NomeDoContato }
  Message.after_commit Waha::NomeDoContato, on: :create unless registrado
end
