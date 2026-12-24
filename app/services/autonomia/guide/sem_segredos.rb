# O que nunca vai para o modelo, em nenhuma leitura do Guia (extraído do `Resumo`, sem mudança, no #4082).
module Autonomia::Guide::SemSegredos
  # Segredo NUNCA sai daqui, em lista ou em item.
  #
  # O corte deste arquivo é por forma, e segredo é justamente o caso em que a
  # forma não denuncia nada: `hmac_token`, `imap_password`, `smtp_password` e o
  # `secret` de webhook são strings curtas, iguaizinhas a um nome de caixa. Iam
  # inteiros para o modelo. Aqui o nome é a única coisa que importa, e vale para
  # qualquer um dos 270 recursos. `pin` (#3106, revisão de segurança): o PIN de duas etapas do WhatsApp
  # (`provider_config.verification_pin`). `qr` (#3326): o código que conecta um celular à caixa de WhatsApp.
  SEGREDOS = %w[
    secret hmac_token inbox_identifier
    password imap_password smtp_password
    token access_token auth_token refresh_token api_key apikey
    private_key client_secret signing_key webhook_secret
    pin qr
  ].freeze

  private

  # Vale em lista e em item único, e desce até o fim: na lista o Hash aninhado
  # cai por forma, mas no item único ele vai inteiro — e era ali que o
  # `provider_config` de uma caixa de WhatsApp levava a chave da API junto.
  # Segredo escondido dentro de um objeto continua sendo segredo.
  def sem_segredos(dados)
    case dados
    when Hash then limpo_de_cascas(dados.reject { |campo, _| segredo?(campo) })
    when Array then dados.map { |valor| sem_segredos(valor) }
    else dados
    end
  end

  # Tirar o segredo de dentro de um objeto deixava a casca: `{"config":{}}`,
  # `{"lista":[{},{}]}`. Não vaza nada, mas na leitura de UM item é token gasto
  # com objeto que não diz mais nada. Some junto com o que estava lá dentro.
  def limpo_de_cascas(dados)
    dados.each_with_object({}) do |(campo, valor), limpo|
      tratado = sem_segredos(valor)
      next if (tratado.is_a?(Hash) || tratado.is_a?(Array)) && tratado.empty? && valor.present?

      limpo[campo] = tratado
    end
  end

  def segredo?(campo)
    nome = campo.to_s.downcase
    SEGREDOS.any? { |proibido| nome == proibido || nome.end_with?("_#{proibido}") }
  end
end
