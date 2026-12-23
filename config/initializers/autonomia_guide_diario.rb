# frozen_string_literal: true

# chat#4085 — o que não herda de ApplicationRecord e o caderno do Guia precisa ver para o desfazer devolver: a etiqueta
# posta numa conversa ou contato (acts-as-taggable-on) e o arquivo ligado a um registro (ActiveStorage).
Rails.application.config.to_prepare do
  unless ActsAsTaggableOn::Tagging <= Autonomia::Guide::Anotavel
    ActsAsTaggableOn::Tagging.include(Autonomia::Guide::Anotavel)
  end
end

ActiveSupport.on_load(:active_storage_attachment) do
  include Autonomia::Guide::Anotavel
  prepend Autonomia::Guide::ArquivoGuardado::NoVinculo
end

ActiveSupport.on_load(:active_storage_blob) do
  prepend Autonomia::Guide::ArquivoGuardado::NoArquivo
end
