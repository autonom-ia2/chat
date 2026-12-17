# O QUE O MODELO SUPÔS, NA HORA DE EMITIR (#3984): o "sim" ao resumo não basta, o cliente confirma cada suposto
# (`SupostosDoPedido`). Fora da `EmitirSeguroGarantia` só pelo tamanho: usa a `cotacao`, o `sim` e o `recusar` dela.
module Autonomia::Agents::Tools::Native::SeguroGarantia::SupostosNaEmissao
  private

  # A garantia que já saiu e a cotação vencida respondem antes (`Emissao`). Recusado, só vale a resposta do cliente à pergunta: por
  # texto, uma mensagem dele depois da que o agente mandou; na ligação, uma fala nova dele (`SimDoCliente#respondeu_depois_de?`).
  def supostos_abertos
    supostos = cotacao.cotacao.dig('garantia', 'supostos').to_h
    return if supostos.empty? || cotacao.vencida? || ja_saiu? || confirmados?

    cotacao.update!(cotacao: cotacao.cotacao.merge('supostos_perguntados' => sim.marco))
    recusar('emissao_sem_confirmacao',
            format(self.class::TEXTO_SUPOSTOS, supostos: supostos.map { |campo, valor| "#{campo}: #{valor}" }.join('; ')))
  end

  def confirmados?
    perguntados = cotacao.cotacao['supostos_perguntados']
    params['supostos_confirmados'] == true && perguntados.present? && sim.respondeu_depois_de?(perguntados)
  end

  # A tentativa parada há mais de `Emissao::EM_CURSO` não conta: a `Emissao` a apaga e começa outra.
  def ja_saiu?
    emissao = Autonomia::Agents::Tools::Native::SeguroGarantia::Emissao
    registros = emissao::Registro.where(account_id: cotacao.account_id, chave_da_garantia: cotacao.chave_da_garantia)
    registros.any? { |registro| registro.estado != emissao::Registro::PREPARANDO || registro.em_curso?(emissao::EM_CURSO) }
  end
end
