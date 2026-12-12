# A conversa está numa ligação com a agente de voz agora (#3606 C4)? Enquanto está, o agente de texto segura a resposta
# (Operate::Responder): o cliente fala com a agente na ligação, e duas respostas ao mesmo tempo, uma por voz e outra
# por escrito, confundem. A mensagem que chega vai para a voz (Waha::Ligacoes::Ia::MensagensNaLigacao) e, depois que a
# ligação acaba, o turno de depois (Voz::DepoisDaLigacaoJob) responde por escrito o que ficou sem resposta.
#
# Só segura a ligação que a agente está atendendo agora: `in_progress`, com a marca da agente, sem pessoa da equipe nela
# e com a ponte de pé (SinalDeVida). A ligação que só toca não segura, e a que a ponte perdeu (o processo morreu) para de
# segurar sozinha quando o sinal vence (~20 s): a varredura (SemPonte) encerra a ligação e o turno de depois responde.
module Autonomia::Agents::Voz::NaLigacao
  module_function

  # A ligação da agente em curso nesta conversa, ou nil.
  def em_curso(conversation)
    return unless conversation.respond_to?(:calls)

    call = Call.da_agente_de_voz.where(account_id: conversation.account_id, conversation_id: conversation.id,
                                       status: Waha::Ligacoes::Ia::Atendimento::EM_CURSO, accepted_by_agent_id: nil)
               .where("calls.meta ->> '#{Waha::Ligacoes::Ia::Atendimento::MARCA}' IS NOT NULL")
               .reorder(created_at: :desc).first
    call if call && Waha::Ligacoes::Ia::SinalDeVida.vivo?(call.id)
  end

  def segura?(conversation)
    em_curso(conversation).present?
  end
end
