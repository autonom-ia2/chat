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
  # Quem recebe a garantia pode ser uma pessoa só nestas: nas fiscais é o órgão, e nas outras um órgão ou uma empresa.
  COM_PESSOA = %w[recursal civel trabalhista].freeze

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

  private

  # Nas judiciais, outra ação ou outro acréscimo é outra cotação. Fora delas, nada: a identidade das cotações já feitas continua a mesma.
  def do_processo
    judicial? ? { 'acao' => garantia['acao'].to_s, 'acrescimo' => garantia['acrescimo'].to_s } : {}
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
