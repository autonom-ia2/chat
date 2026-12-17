# O QUE O MODELO SUPÔS, NA HORA DE EMITIR (#3984): o "sim" ao resumo não basta, o cliente confirma cada suposto
# (`SupostosDoPedido`). Fora da `EmitirSeguroGarantia` só pelo tamanho: usa a `cotacao`, o `sim` e o `recusar` dela.
module Autonomia::Agents::Tools::Native::SeguroGarantia::SupostosNaEmissao
  private

  # A garantia que já saiu responde antes (`Emissao`). Recusado, só vale um "sim" que chegar depois desta recusa: o de agora foi dado
  # sem a pergunta.
  def supostos_abertos
    supostos = cotacao.cotacao.dig('garantia', 'supostos').to_h
    return if supostos.empty? || ja_saiu? || (params['supostos_confirmados'] == true && sim.depois_de?(sim_depois_de))

    cotacao.update!(cotacao: cotacao.cotacao.merge('sim_depois_de' => [sim_depois_de, sim.ultima_mensagem].max))
    recusar('emissao_sem_confirmacao', format(TEXTO_SUPOSTOS, supostos: supostos.map { |campo, valor| "#{campo}: #{valor}" }.join('; ')))
  end

  def sim_depois_de
    cotacao.cotacao['sim_depois_de'].to_i
  end

  def ja_saiu?
    Autonomia::Agents::EmissaoDeGarantia.exists?(account_id: cotacao.account_id, chave_da_garantia: cotacao.chave_da_garantia)
  end
end
