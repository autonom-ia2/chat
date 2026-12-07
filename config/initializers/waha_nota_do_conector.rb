# frozen_string_literal: true

# #1941 — a nota técnica do conector WAHA ("Não foi possível receber uma mensagem") vira um aviso curto e humano.
# Ver Waha::NotaDoConector.
# #3464 — a de envio ("Não foi possível enviar uma mensagem") sai da conversa, e a resposta que não saiu fica como não
# enviada, com o motivo. Ver Waha::NotaDeEnvio. As duas rodam antes do Waha::RichNative::ContractGuard (este arquivo carrega
# antes do whatsapp_rich_native.rb); a de envio marca a escrita como interna para a atividade escondida ficar.
Rails.application.config.to_prepare do
  [Waha::NotaDoConector, Waha::NotaDeEnvio].each do |nota|
    Message.before_create nota if Message._create_callbacks.none? { |callback| callback.filter == nota }
  end
end
