# AS CHAVES DE IDEMPOTÊNCIA do Seguro Auto Justos (#3273): o mesmo pedido de cotação na mesma conversa é a mesma cotação
# (nenhuma chamada nova à Justos), e a mesma proposta (cotação, plano, seleção, parcelas, e-mail, telefone, início e
# código CI) é a mesma proposta (nenhum segundo convert). Dado corrigido muda a chave.
#
# JSON canônico (chaves ordenadas em todos os níveis, como `SeguroViagem::ChaveDaProposta`): o mesmo dado em outra
# ordem de chaves dá a mesma chave. É um HMAC com uma chave derivada do segredo da aplicação, separada por domínio, e
# não um hash que se reverte pelos CPFs ou placas possíveis: a cotação guardada leva a chave, nunca o dado.
module Autonomia::Agents::Tools::Native::SeguroAuto::Chaves
  DOMINIO_DO_PEDIDO = 'seguro_auto/pedido'.freeze
  DOMINIO_DA_PROPOSTA = 'seguro_auto/proposta'.freeze

  module_function

  # `corpo_canonico`: o pedido da cotação já conferido (Hash com chaves em texto).
  def do_pedido(conversation_id:, corpo_canonico:)
    hmac(DOMINIO_DO_PEDIDO, { 'conversa' => conversation_id, 'pedido' => corpo_canonico })
  end

  # Os valores já resolvidos pela ferramenta (e-mail e telefone ausentes trocados pelos guardados). `inicio` é a data
  # de início (Date, texto AAAA-MM-DD ou nil = assim que pagar); `ci` é nil fora da renovação. Um argumento por campo
  # que muda a proposta, nomeado, para nenhum ficar de fora da chave sem querer.
  #
  # E-mail sem espaço nas pontas e em minúsculas, telefone só com os dígitos: o mesmo contato escrito de outro jeito
  # ('Joana@Exemplo.com', '(31) 99999-0000') é a mesma proposta, e não vira `proposta_ja_gerada` (R-C5).
  def da_proposta(cotacao_id:, plano:, selecao:, parcelas:, email:, telefone:, inicio:, ci:) # rubocop:disable Metrics/ParameterLists, Naming/MethodParameterName
    dado = { 'cotacao' => cotacao_id, 'plano' => plano, 'selecao' => selecao, 'parcelas' => parcelas,
             'email' => email.to_s.strip.downcase, 'telefone' => telefone.to_s.delete('^0-9'), 'inicio' => inicio&.to_s, 'ci' => ci }
    hmac(DOMINIO_DA_PROPOSTA, dado)
  end

  def hmac(dominio, dado)
    canonico = Autonomia::Agents::Tools::Native::SeguroViagem::ChaveDaProposta.canonico(dado)
    OpenSSL::HMAC.hexdigest('SHA256', Rails.application.key_generator.generate_key(dominio), JSON.generate(canonico))
  end
end
