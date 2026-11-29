# O PREÇO ANUAL de um plano do Seguro Auto Justos (#3273): transforma o anual fatiado de `POST /pricing`
# (`Justos::Cliente#precificar`: `{ 'total', 'installments' => [{ 'months', 'amount', 'total_amount' }] }`) no preço
# que a cotação guarda e o modelo lê. É a ÚNICA origem do preço mostrado: nunca `plans[].price`, `annual_price` nem o
# `price` do PUT, que são mensais.
#
# Só `months`, `amount` e `total_amount` são lidos (nunca `commission_amount`, `premium_amount` nem `discount`). Todo
# valor sai arredondado a centavos, em texto decimal (`'345.41'`): a API manda `amount: 345.408`, e quem formata em
# reais é `SeguroViagem::Dinheiro.brl`. Resposta sem a forma esperada é `INDISPONIVEL`, como nos recortes do cliente:
# preço faltando nunca vira "R$ 0,00" ao cliente.
module Autonomia::Agents::Tools::Native::SeguroAuto::Precos
  module_function

  # -> { 'total', 'a_vista', 'faixas' => [{ 'de', 'ate', 'total', 'parcela' }], 'max_parcelas' }. Faixa = meses
  # seguidos com o mesmo total; a `parcela` é o `amount` do maior número de meses da faixa.
  def de(annual)
    parcelas = parcelas_de(annual)
    a_vista = parcelas.find { |parcela| parcela[:meses] == 1 }
    total = centavos(annual.to_h['total'])
    indisponivel! if a_vista.nil? || total.nil?

    { 'total' => texto(total), 'a_vista' => texto(a_vista[:total]), 'faixas' => faixas(parcelas),
      'max_parcelas' => parcelas.last[:meses] }
  end

  # As parcelas por número de meses, cada valor já em centavos. Parcela com número que não se lê é resposta estranha.
  # O mesmo número de meses duas vezes (a API manda `payment_method` em cada parcela; existem cartão e Pix) só conta se
  # os valores forem iguais: com valor diferente não há como saber qual vale, e preço trocado é tão ruim quanto
  # preço faltando.
  def parcelas_de(annual)
    lidas = Array(annual.to_h['installments']).map { |parcela| lida(parcela.to_h) }
    indisponivel! if lidas.any? { |parcela| parcela.value?(nil) }

    uma_por_meses(lidas).sort_by { |parcela| parcela[:meses] }
  end

  def uma_por_meses(lidas)
    por_meses = lidas.group_by { |parcela| parcela[:meses] }.values
    indisponivel! if por_meses.any? { |mesmos_meses| mesmos_meses.uniq.size > 1 }

    por_meses.map(&:first)
  end

  def lida(parcela)
    { meses: Integer(parcela['months'].to_s, 10, exception: false), parcela: centavos(parcela['amount']),
      total: centavos(parcela['total_amount']) }
  end

  def faixas(parcelas)
    seguidas = parcelas.slice_when { |antes, depois| depois[:meses] != antes[:meses] + 1 || depois[:total] != antes[:total] }
    seguidas.map do |faixa|
      { 'de' => faixa.first[:meses], 'ate' => faixa.last[:meses], 'total' => texto(faixa.first[:total]),
        'parcela' => texto(faixa.last[:parcela]) }
    end
  end

  # nil quando não é número.
  def centavos(valor)
    BigDecimal(valor.to_s, exception: false)&.round(2)
  end

  def texto(valor)
    ActiveSupport::NumberHelper.number_to_rounded(valor, precision: 2)
  end

  def indisponivel!
    Autonomia::Seguradoras::Justos::Recortes.indisponivel!
  end
end
