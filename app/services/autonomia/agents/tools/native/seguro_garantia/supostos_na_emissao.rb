# O QUE O MODELO SUPÔS, NA HORA DE EMITIR (#3984): o "sim" ao resumo não basta, o cliente confirma cada suposto
# (`SupostosDoPedido`). Fora da `EmitirSeguroGarantia` só pelo tamanho: usa a `cotacao`, o `sim` e o `recusar` dela.
module Autonomia::Agents::Tools::Native::SeguroGarantia::SupostosNaEmissao
  private

  # A garantia que já saiu e a cotação vencida respondem antes (`Emissao`). Recusado, só vale a resposta do cliente à pergunta: por
  # texto, uma mensagem dele depois da que o agente mandou; na ligação, uma fala dele depois da pergunta que a agente começou depois da
  # recusa (`SimDoCliente#respondeu_depois_de?`).
  def supostos_abertos
    supostos = cotacao.cotacao.dig('garantia', 'supostos').to_h
    return if supostos.empty? || cotacao.vencida? || ja_saiu? || confirmados?

    cotacao.update!(cotacao: cotacao.cotacao.merge('supostos_perguntados' => sim.marco)) unless ja_perguntado?
    recusar('emissao_sem_confirmacao',
            format(self.class::TEXTO_SUPOSTOS, supostos: supostos.map { |campo, valor| "#{campo}: #{valor}" }.join('; ')))
  end

  def confirmados?(marco = perguntados)
    params['supostos_confirmados'] == true && marco.present? && sim.respondeu_depois_de?(marco)
  end

  # Conferido de novo antes e depois da proposta (`Emissao#ainda_quer?`): o canal pode recusar um bloco da pergunta só depois do "sim".
  # O marco é relido do banco: a recusa (SimDoCliente.recusa_do_canal) pode ter chegado depois de a cotação ser lida.
  def supostos_caiu?
    return false if cotacao.cotacao.dig('garantia', 'supostos').blank?

    !confirmados?(cotacao.class.where(id: cotacao.id).pick(:cotacao).to_h['supostos_perguntados'])
  end

  # Por texto, a pergunta já saiu e a resposta ainda vem: um marco novo, depois dela, recusaria o "sim" seguinte. Com a resposta já
  # lida, o marco anda: sem isso, a chamada repetida no mesmo turno, só trocando o parâmetro, emitiria. Na ligação, ele sempre anda: a
  # fala da agente que veio depois dele pode não ser a pergunta.
  def ja_perguntado?
    return false if delivery.na_ligacao? || perguntados.blank?

    sim.pergunta_depois_de(perguntados).present? && !sim.respondeu_depois_de?(perguntados)
  end

  def perguntados
    cotacao.cotacao['supostos_perguntados']
  end

  # Só a que já saiu ou pode ter saído, como a que parou no meio da emissão: a que está em curso pode devolver a vez e deixar esta
  # chamada emitir sem a pergunta.
  def ja_saiu?
    registro = Autonomia::Agents::EmissaoDeGarantia
    da_garantia = registro.where(account_id: cotacao.account_id, chave_da_garantia: cotacao.chave_da_garantia)
    parada = Autonomia::Agents::Tools::Native::SeguroGarantia::Emissao::EM_CURSO.ago
    da_garantia.exists?(estado: [registro::INCERTA, registro::EMITIDA]) || da_garantia.exists?(estado: registro::EMITINDO, tentada_em: ..parada)
  end
end
