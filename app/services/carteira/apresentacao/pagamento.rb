# O pagamento que a apólice traz (#4146), para a gaveta do seguro: `pagamento` e `corretorNaApolice`, lidos do PDF guardado
# (Carteira::Coberturas.pagamento_de). Nulos quando o PDF ainda não foi lido, está para conferir ou não diz: a gaveta não mostra o bloco.
# `lendoPagamento`: a leitura está em andamento, e a gaveta espera por ela.
#
# A apólice não diz o que já foi pago. `proxima` (a primeira que vence de hoje em diante, no hoje da conta) e `aVencer` (quantas e
# quanto) são só conta de data: nulas no seguro cancelado e quando pode faltar parcela.
module Carteira::Apresentacao::Pagamento
  module_function

  def de(apolice, hoje)
    para_conferir = Carteira::Coberturas.de(apolice).to_h.key?('diferente')
    lido = para_conferir ? {} : Carteira::Coberturas.pagamento_de(apolice).to_h
    { pagamento: (na_tela(lido, apolice, hoje) if lido.except('corretor').present?), corretorNaApolice: corretor(lido['corretor']),
      lendoPagamento: !para_conferir && !Carteira::Coberturas.completa?(apolice) && Carteira::Coberturas.lendo?(apolice) }
  end

  def na_tela(lido, apolice, hoje)
    parcelas = Array(lido['parcelas'])
    a_vencer = apolice.cancelado_em || lido['incompleta'] ? [] : parcelas.select { |parcela| parcela['vencimento'] >= hoje.iso8601 }
    { quantidade: lido['quantidade'], valorDeCada: Carteira::Campos.em_reais(lido['valor_de_cada_centavos']), forma: lido['forma'],
      incompleta: lido['incompleta'] == true, parcelas: parcelas.map { |parcela| da_parcela(parcela) },
      proxima: proxima(a_vencer.first, hoje), aVencer: soma(a_vencer) }
  end

  def proxima(parcela, hoje) = parcela && { **da_parcela(parcela), hoje: parcela['vencimento'] == hoje.iso8601 }

  def soma(parcelas) = parcelas.presence && { quantas: parcelas.size, valor: Carteira::Campos.em_reais(parcelas.sum { |uma| uma['valor_centavos'] }) }

  def da_parcela(parcela) = { vence: parcela['vencimento'], valor: Carteira::Campos.em_reais(parcela['valor_centavos']) }

  def corretor(lido) = lido.presence && { nome: lido['nome'], susep: lido['susep'] }
end
