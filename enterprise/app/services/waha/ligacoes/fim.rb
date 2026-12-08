# O fim do registro da ligação da caixa WAHA no painel (#3502): fecha o `Call`, marca a conversa e avisa os navegadores,
# para nenhum cartão ficar "tocando" ou "em ligação" para sempre. Chamar com a linha do `Call` travada.
module Waha::Ligacoes::Fim
  # O motor não conhece mais a ligação: acabou e o aviso do fim se perdeu, ou ela nunca chegou a ele.
  FORA_DO_MOTOR = 'not_in_engine'.freeze
  # Tocou mais do que o motor deixa tocar (3 min) e o aviso do fim não chegou.
  TOQUE_ESGOTADO = 'ringing_timeout'.freeze

  module_function

  def encerrar!(call, status, **atributos)
    meta = (call.meta || {}).except(Waha::Ligacoes::Atendimento::RESERVA).merge('ended_at' => Time.zone.now.to_i)
    call.update!(status: status, meta: meta, **atributos)
    conversa = call.conversation
    conversa.update!(additional_attributes: (conversa.additional_attributes || {}).merge('call_status' => call.display_status))
    call.broadcast_voice_call_event('ended', status: call.display_status, end_reason: call.end_reason,
                                             duration_seconds: call.duration_seconds,
                                             accepted_by_agent_id: call.accepted_by_agent_id,
                                             accepted_by_agent_name: call.accepted_by_agent&.available_name)
  end

  # O motor perdeu a ligação. Com o estado que ele ainda guarda (acabou há menos de 2 min), fecha como ele diz; sem
  # nada, a em curso vira encerrada (com a duração) e a que tocava vira perdida.
  def sumiu!(call, estado = nil)
    return encerrar!(call, estado['status'], end_reason: estado['reason'].presence || FORA_DO_MOTOR) if terminou_no_motor?(estado)
    return encerrar!(call, 'no_answer', end_reason: FORA_DO_MOTOR) unless call.in_progress?

    encerrar!(call, 'completed', end_reason: FORA_DO_MOTOR, duration_seconds: call.started_at && (Time.current - call.started_at).to_i)
  end

  def terminou_no_motor?(estado)
    Call::TERMINAL_STATUSES.include?(estado.to_h['status'])
  end
end
