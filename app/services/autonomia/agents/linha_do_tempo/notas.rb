# As notas da memória da conversa (LinhaDoTempo, #3606): as internas da equipe, só na versão neutra (NotaParaOAgente),
# e as do encaminhamento. Só com a Fase 2 da conta, a mesma chave das mensagens da equipe no histórico do texto
# (Operate::HistoricoDaEquipe): o portão é decidido aqui, igual para o texto e para a voz.
module Autonomia::Agents::LinhaDoTempo::Notas
  LinhaDoTempo = Autonomia::Agents::LinhaDoTempo

  module_function

  # [[quando, linha]], vazio sem a Fase 2.
  def itens(conversation)
    return [] unless Autonomia::Agents::Fase2.ligada?(conversation.account)

    da_equipe(conversation) + do_encaminhamento(conversation)
  end

  # [quando, linha] das notas privadas que uma pessoa da equipe escreveu: só a versão neutra, com o fato útil
  # (NotaParaOAgente), nunca a nota crua. Sem versão em dia (nota nova, antiga ou editada), a nota fica de fora deste
  # turno e a neutralização é enfileirada; "nada a usar" ou falha também ficam de fora.
  def da_equipe(conversation)
    conversation.messages.where(private: true, sender_type: 'User').where.not(message_type: :activity).includes(:sender)
                .reorder(created_at: :desc, id: :desc).limit(LinhaDoTempo::MAX_NOTAS).to_a.filter_map do |nota|
      Autonomia::Agents::NotaParaOAgente.enfileirar(nota)
      fato = Autonomia::Agents::NotaParaOAgente.fato(nota)
      quem = LinhaDoTempo.nome(nota.sender&.name) || 'alguém da equipe'
      [nota.created_at, "Nota interna da equipe, de #{quem}: #{LinhaDoTempo.citado(fato)}"] if fato
    end
  end

  # [quando, linha] das notas que o sistema deixa ao chamar a equipe: o pedido de pessoa na ligação
  # (Voz::AvisoAEquipe) e o que a IA não conseguiu antes de encaminhar (NotaDoEncaminhamento). O `content_attributes` é
  # texto serializado: o LIKE é a peneira barata, e a marca exata decide, como em `Tools::NotaInterna.postada?`. As duas
  # saem em nome do robô da caixa, ou sem remetente quando a caixa não tem robô: a peneira fica só nessas notas.
  def do_encaminhamento(conversation)
    marcas = [Autonomia::Agents::Voz::AvisoAEquipe::MARCA_DA_NOTA, Autonomia::Agents::NotaDoEncaminhamento::CHAVE]
    peneira = Array.new(marcas.size, 'messages.content_attributes::text LIKE ?').join(' OR ')
    conversation.messages.where(private: true, sender_type: ['AgentBot', nil]).where(peneira, *marcas.map { |marca| "%#{marca}%" })
                .reorder(created_at: :desc, id: :desc).limit(LinhaDoTempo::MAX_NOTAS).to_a.filter_map do |nota|
      texto = nota.content.to_s.squish.presence
      next unless texto && marcas.any? { |marca| nota.content_attributes.to_h[marca].present? }

      [nota.created_at, "Nota do encaminhamento à equipe: #{LinhaDoTempo.citado(texto.truncate(LinhaDoTempo::MAX_NOTA))}"]
    end
  end
end
