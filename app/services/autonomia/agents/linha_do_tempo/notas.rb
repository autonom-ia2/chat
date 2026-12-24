# As notas da memória da conversa (LinhaDoTempo, #3606): só as internas da equipe, só na versão neutra (NotaParaOAgente),
# e só com a opção do agente (DESLIGADA por padrão) e a Fase 2 da conta, igual para o texto e para a voz. As notas do
# sistema ficam de fora (decisão do Rodrigo, 10/12).
module Autonomia::Agents::LinhaDoTempo::Notas
  module_function

  # [[quando, linha]]; vazio com a opção desligada ou sem a Fase 2.
  def itens(conversation, agent)
    return [] unless agent&.le_notas_da_equipe? && Autonomia::Agents::Fase2.ligada?(conversation.account)

    da_equipe(conversation)
  end

  # [quando, linha] das notas privadas que uma pessoa da equipe escreveu: só a versão neutra, com o fato útil, nunca a
  # nota crua. Sem versão em dia (nota nova, antiga ou editada), a nota fica de fora deste turno e a neutralização é
  # enfileirada; "nada a usar" ou falha também ficam de fora.
  def da_equipe(conversation)
    todas = conversation.messages.where(private: true, sender_type: 'User').where.not(message_type: :activity)
    notas = Carteira::CorteDoHistorico.nesta(todas, conversation).includes(:sender)
                                      .reorder(created_at: :desc, id: :desc).limit(Autonomia::Agents::LinhaDoTempo::MAX_NOTAS)
    notas.to_a.filter_map do |nota|
      Autonomia::Agents::NotaParaOAgente.enfileirar(nota)
      fato = Autonomia::Agents::NotaParaOAgente.fato(nota)
      quem = Autonomia::Agents::LinhaDoTempo.nome(nota.sender&.name) || 'alguém da equipe'
      [nota.created_at, "Nota interna da equipe, de #{quem}: #{Autonomia::Agents::LinhaDoTempo.citado(fato)}"] if fato
    end
  end
end
