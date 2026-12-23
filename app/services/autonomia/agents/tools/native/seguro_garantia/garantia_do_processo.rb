# AS GARANTIAS DE PROCESSO (#4021): recursal, cível, trabalhista e as fiscais valem por anos, não até uma data, e as judiciais levam um
# acréscimo sobre o valor. Fora do `PedidoDeGarantia` só pelo tamanho.
module Autonomia::Agents::Tools::Native::SeguroGarantia::GarantiaDoProcesso
  # Os tipos de ação de todas as judiciais; o de cada uma é conferido no pedido.
  ACOES = Autonomia::Seguradoras::Akad::PedidoDeCotacao::ACOES.values.flat_map(&:keys).uniq.freeze
  # Os anos que cada uma pode valer, conferidos na homologação da Akad; o primeiro vale quando o cliente não pede outro. Nas fiscais, só 5.
  ANOS_DE = { 'recursal' => Autonomia::Seguradoras::Akad::PedidoDeCotacao::ANOS.keys, 'civel' => [2, 3, 4, 5], 'trabalhista' => [3, 4, 5],
              'execucao_fiscal' => [5], 'fiscal_antecipatoria' => [5] }.freeze
  # O acréscimo quando a decisão não diz outro: os 30% do art. 835, § 2º, do CPC, o padrão do mercado. A Akad aceita de 0 a 30.
  ACRESCIMO_PADRAO = 30
  ACRESCIMO_MAXIMO = 30
  # O que vai à Akad quando o cliente tem, sem ser exigido: na fiscal antecipatória, o débito pode ter só o auto ou só a CDA.
  OPCIONAIS_DE = { 'fiscal_antecipatoria' => %w[cda auto_de_infracao] }.freeze
  # Quem recebe a garantia pode ser uma pessoa só nestas: nas fiscais é o órgão, e nas outras um órgão ou uma empresa.
  COM_PESSOA = %w[recursal civel trabalhista].freeze
  # Já existe o processo judicial, e o número dele tem sempre 20 dígitos (a numeração única do CNJ). Cortado, ou com o número da vara
  # junto, seria outra garantia para a trava, e a apólice sairia com o número errado (#4061).
  COM_PROCESSO = %w[recursal civel trabalhista execucao_fiscal].freeze
  DIGITOS_DO_PROCESSO = 20
  # A raiz do CNPJ: a matriz e a filial são a mesma empresa no processo.
  RAIZ_DO_CNPJ = 8

  def judicial? = self.class::JUDICIAIS.include?(modalidade)

  # Quanto a apólice cobre: o valor mais o acréscimo.
  def valor_segurado
    garantia['valor_da_garantia'] * (1 + (BigDecimal(acrescimo_do_valor.to_s) / 100))
  end

  # O acréscimo que entra no valor segurado: no recursal, os 30% que a Justiça do Trabalho exige.
  def acrescimo_do_valor
    return Autonomia::Seguradoras::Akad::PedidoDeCotacao::ACRESCIMO_DO_RECURSAL.to_i if modalidade == 'recursal'

    judicial? ? garantia['acrescimo'] : 0
  end

  # Acima de 30, a seguradora não faz: é com a equipe, e não um dado a perguntar de novo (#4061).
  def acrescimo_acima_do_teto?
    judicial? && BigDecimal(@params['acrescimo'].to_s, exception: false).to_f > ACRESCIMO_MAXIMO
  end

  # Cada CDA e cada auto de infração do débito, para achar a garantia dele com outro número de processo (`UmaPorProcesso.mesma_divida?`).
  # Várias vêm separadas por vírgula.
  def dividas
    { 'cda' => garantia['cda'], 'auto' => garantia['auto_de_infracao'] }.flat_map do |tipo, numeros|
      numeros.to_s.tr(';', ',').split(',').map { |numero| numero_comparavel(numero) }.compact_blank
             .map { |numero| [tipo, garantia['cnpj_da_empresa'].first(RAIZ_DO_CNPJ), numero].join(':') }
    end
  end

  private

  # O número do edital, do contrato ou do processo, como o cliente mandou. A fiscal antecipatória pode vir antes do processo judicial, e
  # leva o número do administrativo, que não tem tamanho certo: "a distribuir" não é número.
  def numero_do_documento
    numero = texto('numero_do_documento')
    digitos = numero.to_s.delete('^0-9')
    return (do_cnj(digitos) if digitos.length == DIGITOS_DO_PROCESSO) if COM_PROCESSO.include?(modalidade)

    numero unless judicial? && digitos.empty?
  end

  # Vai assim na apólice, sem o que o modelo tenha escrito junto: 0000000-00.0000.0.00.0000.
  def do_cnj(digitos)
    "#{digitos[0, 7]}-#{digitos[7, 2]}.#{digitos[9, 4]}.#{digitos[13]}.#{digitos[14, 2]}.#{digitos[16, 4]}"
  end

  # "Pregão 012/2026" e "12/2026" são o mesmo documento: havendo números, só eles contam.
  def numero_comparavel(valor)
    digitos = valor.to_s.delete('^0-9').each_char.drop_while { |digito| digito == '0' }.join
    digitos.presence || valor.to_s.upcase.delete('^A-Z')
  end

  # O que faz duas garantias judiciais serem a mesma: a empresa e o processo. A modalidade, quem recebe e a ação ficam de fora: escritos de
  # outro jeito noutra conversa, dariam ao mesmo processo a segunda apólice. Com algum deles diferente depois de emitida, a equipe confere
  # (`UmaPorProcesso`).
  def identidade_do_processo
    { 'modalidade' => 'judicial', 'empresa' => garantia['cnpj_da_empresa'].first(RAIZ_DO_CNPJ),
      'numero' => numero_comparavel(garantia['numero_do_documento']) }
  end

  # Sem pedido do cliente, o primeiro da lista; nas fiscais, sempre 5.
  def anos
    lista = ANOS_DE.fetch(modalidade, [])
    return lista.first if @params['anos'].blank? || lista.one?

    numero = Integer(@params['anos'].to_s, 10, exception: false)
    numero if lista.include?(numero)
  end

  # De 0 a 30. Sem ele, os 30 do padrão.
  def acrescimo
    return ACRESCIMO_PADRAO if @params['acrescimo'].blank?

    numero = Integer(@params['acrescimo'].to_s, 10, exception: false)
    numero if numero&.between?(0, ACRESCIMO_MAXIMO)
  end
end
