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
  DDI = '55'.freeze
  DIGITOS_COM_DDI = [12, 13].freeze

  module_function

  # `corpo_canonico`: o pedido da cotação já conferido (Hash com chaves em texto).
  def do_pedido(conversation_id:, corpo_canonico:)
    hmac(DOMINIO_DO_PEDIDO, { 'conversa' => conversation_id, 'pedido' => corpo_canonico })
  end

  # Os valores já resolvidos pela ferramenta (e-mail e telefone ausentes trocados pelos guardados). `inicio` é a data
  # de início (Date, texto AAAA-MM-DD ou nil = assim que pagar); `ci` é nil fora da renovação. Um argumento por campo
  # que muda a proposta, nomeado, para nenhum ficar de fora da chave sem querer.
  #
  # Cada campo vai à chave numa forma só, para o mesmo dado escrito de outro jeito ser a mesma proposta e não virar
  # `proposta_ja_gerada` (R-C5) num retry do modelo: e-mail sem espaço nas pontas e em minúsculas; telefone só com os
  # dígitos, sem o zero de operadora e sem o DDI 55 ('+55 (31) 99999-0000' = '031 99999-0000' = '31999990000');
  # parcelas como número (10 = '10'); código CI sem espaço nas pontas e em maiúsculas; início em texto AAAA-MM-DD, com
  # nil e '' iguais (assim que pagar).
  def da_proposta(cotacao_id:, plano:, selecao:, parcelas:, email:, telefone:, inicio:, ci:) # rubocop:disable Metrics/ParameterLists, Naming/MethodParameterName
    dado = { 'cotacao' => cotacao_id, 'plano' => plano, 'selecao' => selecao, 'parcelas' => Integer(parcelas.to_s, 10, exception: false),
             'email' => email.to_s.strip.downcase, 'telefone' => telefone_canonico(telefone), 'inicio' => inicio.to_s.presence,
             'ci' => ci.to_s.strip.upcase.presence }
    hmac(DOMINIO_DA_PROPOSTA, dado)
  end

  # Primeiro saem os zeros do começo: nenhum DDD começa com 0, então eles são o zero de operadora ('031 99999-0000') ou
  # o prefixo internacional ('0055...'). Depois, com 12 ou 13 dígitos, os dois primeiros são o DDI 55 (DDD + 8 ou 9
  # dígitos têm 10 ou 11). Telefone de DDD 55 sem DDI tem 10 ou 11 dígitos e fica como está.
  def telefone_canonico(telefone)
    digitos = sem_zeros_no_comeco(telefone.to_s.delete('^0-9'))
    DIGITOS_COM_DDI.include?(digitos.length) ? digitos.delete_prefix(DDI) : digitos
  end

  def sem_zeros_no_comeco(digitos)
    digitos.each_char.drop_while { |digito| digito == '0' }.join
  end

  def hmac(dominio, dado)
    canonico = Autonomia::Agents::Tools::Native::SeguroViagem::ChaveDaProposta.canonico(dado)
    OpenSSL::HMAC.hexdigest('SHA256', Rails.application.key_generator.generate_key(dominio), JSON.generate(canonico))
  end
end
