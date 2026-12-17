# O AVISO À EQUIPE FORA DO TURNO (#3967): a apólice que demora, o documento que o agente não pôde mandar e a emissão sem confirmação
# aparecem quando ninguém está falando. A nota privada sozinha não seria vista, porque a conversa pode estar resolvida ou só com o
# agente. Por isso, antes da nota, a conversa vai para a equipe pelo caminho de sempre (`bot_handoff!`): abre e entra na fila de
# quem atende. A que já está aberta com uma pessoa, ou à espera de uma, fica como está. Quando a passagem não chega a ninguém (a regra
# da Atribuição entregou a outro agente de IA, ou o banco falhou), o aviso vai aos administradores, como na voz.
#
# Uma vez por falha e assunto: com a nota na conversa, nada se repete, e a que a equipe resolver depois não é reaberta.
module Autonomia::Agents::Tools::Native::SeguroGarantia::AvisoAEquipe
  Falhas = Autonomia::Agents::Tools::Native::SeguroGarantia::FalhasDaGarantia

  module_function

  # -> true com a nota na conversa, agora ou antes. Sem ela, ou sem ter como chamar alguém, a próxima passada tenta de novo.
  def avisar(conversa, falha, assunto, **dados)
    return true if Falhas.avisada?(conversa, falha, assunto)

    alguem_chamado?(conversa) && Falhas.nota(conversa, falha, assunto, **dados).present?
  end

  # O contato bloqueado não gera aviso aos administradores: aí a passagem feita basta para a nota sair.
  def alguem_chamado?(conversa)
    passou = passar(conversa)
    com_pessoa?(::Conversation.find(conversa.id)) || Autonomia::Agents::Voz::AvisoAEquipe.avisar_administradores(conversa) || passou
  rescue StandardError => e
    Rails.logger.warn("[autonomia][seguro_garantia] aviso_falhou conv=#{conversa.id} #{e.class}")
    ChatwootExceptionTracker.new(e, account: conversa.account).capture_exception
    false
  end

  def passar(conversa)
    travada = ::Conversation.find(conversa.id)
    travada.with_lock { travada.bot_handoff! unless com_pessoa?(travada) }
    true
  rescue StandardError => e
    Rails.logger.warn("[autonomia][seguro_garantia] passagem_falhou conv=#{conversa.id} #{e.class}")
    ChatwootExceptionTracker.new(e, account: conversa.account).capture_exception
    false
  end

  # Com uma pessoa, à espera de uma, ou com o convite que a Atribuição mandou e ainda vale.
  def com_pessoa?(conversa)
    conversa.open? && (conversa.assignee_id.present? || conversa.bot_handoff_waiting? || ::Crm::Entrega::Marca.convite_aberto?(conversa))
  end
end
