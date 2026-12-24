# As parcelas de um seguro como o agente as lê (#4146), do que está escrito na apólice (Carteira::Coberturas.parcelas_de). A apólice
# não diz o que já foi pago: quem diz isso ao cliente é a orientação da ferramenta.
module Carteira::SegurosParaOAgente::Pagamento
  INCOMPLETO = 'pode faltar parcela aqui: a que não está, consulte de novo com a pergunta dele em `procurar`'.freeze

  module_function

  # lidas: { 'parcelas', 'quantidade', 'valor_de_cada_centavos', 'forma', 'incompleta' }. -> o hash com o que a apólice diz.
  # `proxima`: a primeira que vence de hoje em diante, para o modelo não errar a conta. Se pode faltar parcela, não se sabe qual é.
  def do_seguro(lidas, hoje)
    parcelas = Array(lidas['parcelas'])
    proxima = parcelas.find { |parcela| parcela['vencimento'] >= hoje.iso8601 } unless lidas['incompleta']
    { quantas: lidas['quantidade'], valor_de_cada: em_reais(lidas['valor_de_cada_centavos']), forma: lidas['forma'],
      proxima: (em_texto(proxima) if proxima), parcelas: parcelas.map { |parcela| em_texto(parcela) }.presence,
      atencao: (INCOMPLETO if lidas['incompleta']) }.compact
  end

  def em_texto(parcela) = "#{parcela['vencimento']}: #{em_reais(parcela['valor_centavos'])}"

  def em_reais(centavos)
    centavos && ActiveSupport::NumberHelper.number_to_currency(Carteira::Campos.em_reais(centavos), unit: 'R$ ', separator: ',', delimiter: '.')
  end
end
