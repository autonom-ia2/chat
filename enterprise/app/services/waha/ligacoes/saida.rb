# O cliente atendeu a ligação feita pelo atendente (#3509): o `Call` passa a em curso (o tempo conta daqui), a conversa
# e a linha mudam, e o navegador de quem ligou recebe `voice_call.accepted` (o cartão vira "em ligação"). O áudio já
# estava conectado desde o toque; o status no próprio socket costuma chegar antes, e este aviso só confirma.
module Waha::Ligacoes::Saida
  EM_CURSO = 'in_progress'.freeze

  module_function

  def atendeu!(call, evento)
    atendida = call.with_lock do
      next false unless call.status == 'ringing'

      call.update!(status: EM_CURSO, started_at: inicio(evento))
      conversa = call.conversation
      conversa.update!(additional_attributes: (conversa.additional_attributes || {}).merge('call_status' => call.display_status))
      true
    end
    return unless atendida

    call.broadcast_voice_call_event('accepted', direction: call.direction_label, accepted_by_agent_id: call.accepted_by_agent_id,
                                                accepted_by_agent_name: call.accepted_by_agent&.available_name,
                                                started_at: call.started_at.to_i)
    Waha::Ligacoes::LinhaDeSaida.atendeu!(call)
  end

  # `answeredAt` do motor (ISO 8601 ou segundos), ou agora.
  def inicio(evento)
    valor = evento['answeredAt']
    segundos = valor.is_a?(Numeric) ? valor : Integer(valor.to_s, exception: false)
    return Time.zone.at(segundos) if segundos

    Time.zone.parse(valor.to_s) || Time.current
  rescue ArgumentError
    Time.current
  end
end
