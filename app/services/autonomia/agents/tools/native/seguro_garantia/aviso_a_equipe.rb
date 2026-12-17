# O AVISO À EQUIPE FORA DO TURNO (#3967): a apólice que demora, o documento que o agente não pôde mandar e a emissão sem confirmação
# aparecem quando ninguém está falando. A nota privada sozinha não seria vista, porque a conversa pode estar resolvida ou só com o
# agente. Por isso, antes da nota, a conversa vai para a equipe pelo caminho de sempre (`bot_handoff!`): abre e entra na fila de
# quem atende. A que já está aberta com uma pessoa, ou à espera de uma, fica como está.
#
# Uma vez por falha e emissão: com a nota na conversa, nada se repete, e a que a equipe resolver depois não é reaberta.
module Autonomia::Agents::Tools::Native::SeguroGarantia::AvisoAEquipe
  Falhas = Autonomia::Agents::Tools::Native::SeguroGarantia::FalhasDaGarantia

  module_function

  # -> true com a nota na conversa, agora ou antes. Sem ela, a próxima passada tenta de novo.
  def avisar(conversa, falha, assunto, **dados)
    return true if Falhas.avisada?(conversa, falha, assunto)

    chamar_alguem(conversa)
    Falhas.nota(conversa, falha, assunto, **dados).present?
  end

  # A passagem que falha não segura a nota.
  def chamar_alguem(conversa)
    travada = ::Conversation.find(conversa.id)
    travada.with_lock do
      com_alguem = travada.open? && (travada.assignee_id.present? || travada.bot_handoff_waiting?)
      travada.bot_handoff! unless com_alguem
    end
  rescue StandardError => e
    Rails.logger.warn("[autonomia][seguro_garantia] passagem_falhou conv=#{conversa.id} #{e.class}")
  end
end
