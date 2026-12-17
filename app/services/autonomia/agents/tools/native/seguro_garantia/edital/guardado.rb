# A LEITURA GUARDADA (#3967): cifrada, porque a decisão trabalhista traz o nome e o CPF de quem moveu a ação, e o meta do anexo e o
# cache são texto aberto. O que não abre (chave trocada, formato antigo) vale como nunca lido.
module Autonomia::Agents::Tools::Native::SeguroGarantia::Edital::Guardado
  DOMINIO = 'autonomia/garantia/edital_lido'.freeze

  module_function

  def cifrar(lido)
    cifra.encrypt_and_sign(lido)
  end

  def abrir(guardado)
    cifra.decrypt_and_verify(guardado) if guardado.is_a?(String)
  rescue ActiveSupport::MessageEncryptor::InvalidMessage, ActiveSupport::MessageVerifier::InvalidSignature
    nil
  end

  def cifra
    ActiveSupport::MessageEncryptor.new(Rails.application.key_generator.generate_key(DOMINIO, ActiveSupport::MessageEncryptor.key_len),
                                        serializer: JSON)
  end
end
