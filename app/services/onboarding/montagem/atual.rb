# A proposta do jeito que a conta está agora (#4087). A pessoa pode ter mexido no funil, nas etiquetas ou no agente pelas
# telas de sempre depois da montagem: a correção parte do que está lá, e não do que o Guia propôs.
module Onboarding::Montagem::Atual
  module_function

  # -> a proposta em hash de texto, ou nil quando nada foi montado.
  def de(account)
    proposta = Onboarding::Montagem::Ficha.new(account).proposta
    return if proposta.nil?

    montado = Onboarding::Montagem::Montador.montado(account)
    proposta.merge('funil' => funil(proposta['funil'], montado.funil), 'etiquetas' => etiquetas(proposta['etiquetas'], account),
                   'agente' => proposta['agente'].merge({ 'nome' => montado.agente&.name }.compact))
  end

  def funil(proposto, funil)
    return proposto if funil.nil?

    etapas = funil.stages.order(:position, :id).map { |etapa| etapa_de(etapa) }
    proposto.merge('nome' => funil.name, 'venda' => funil.counts_as_sale, 'etapas' => etapas)
  end

  # Com o id: no pedido que tira uma etapa e muda o nome de outra, os clientes seguem na etapa deles.
  def etapa_de(etapa)
    { 'id' => etapa.id, 'nome' => etapa.name, 'quando' => etapa.metadata.to_h['ai_criteria'].to_s }
  end

  # As propostas que existem na conta.
  def etiquetas(propostas, account)
    da_conta = account.labels.index_by(&:title)
    propostas.filter_map do |dados|
      etiqueta = da_conta[Onboarding::Montagem::Montador.titulo(dados['nome'])]
      dados.merge('quando' => etiqueta.description.to_s) if etiqueta
    end
  end
end
