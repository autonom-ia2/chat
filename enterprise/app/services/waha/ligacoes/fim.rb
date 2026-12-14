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
    call.conversation.mesclar_atributos!('call_status' => call.display_status)
    # A ligação da API oficial (#3759) tem a linha da conversa no registro do Voice, não a do conector WAHA.
    Voice::CallMessageBuilder.new(call).update_status!(status: status, duration_seconds: call.duration_seconds) if call.whatsapp?
    call.broadcast_voice_call_event('ended', status: call.display_status, end_reason: call.end_reason,
                                             duration_seconds: call.duration_seconds,
                                             accepted_by_agent_id: call.accepted_by_agent_id,
                                             accepted_by_agent_name: call.accepted_by_agent&.available_name)
    pedir_o_resumo_das_falas(call)
    Whatsapp::Ligacoes::GravacoesDaPortaJob.depois_da_ligacao(call)
    Waha::Ligacoes::LinhaDoHibrido.sem_conversa!(call)
    Waha::Ligacoes::Ouvintes.acabou!(call)
  end

  # #3606 (P6): a ligação da agente de IA já tem as falas dos dois lados: o resumo sai delas logo depois do fim, sem
  # esperar a gravação (que pode nem vir). "fazendo" já, para a conversa dizer que ele vem; a espera deixa chegar a
  # última fala. Sem chave, o job grava `sem_chave`; o que travar vira `nao_deu` (Resumo.preso?). A gravação que chega
  # depois não pede outro (Gravacao#confirmar_guardada só pede sem estado).
  ESPERA_DO_RESUMO = 20.seconds

  def pedir_o_resumo_das_falas(call)
    meta = call.meta.to_h
    return if meta[Waha::Ligacoes::Ia::Atendimento::MARCA].blank? || meta[Waha::Ligacoes::Ia::Ligacao::FALAS].blank?
    return if Waha::Ligacoes::Resumo.estado(call).present?

    Waha::Ligacoes::Resumo.new(call).marcar!(estado: 'fazendo')
    Waha::Ligacoes::ResumoJob.set(wait: ESPERA_DO_RESUMO).perform_later(call.id)
  end

  # Quem passou a ligação sumiu e ninguém da caixa a pegou com o cliente na música (#3512): o painel encerra no motor
  # e na conversa, que fica com "Escrever para o cliente". Mesmo motivo do motor quando a espera fica sem ninguém.
  SEM_NINGUEM = 'hold_abandoned'.freeze

  def sem_ninguem!(call, motor)
    encerrar_no_motor(call, motor)
    desde = nil
    encerrou = call.with_lock do
      next false if call.terminal?

      desde = call.meta.to_h[Waha::Ligacoes::Espera::CHAVE]
      encerrar!(call, 'completed', end_reason: SEM_NINGUEM, duration_seconds: call.started_at && (Time.current - call.started_at).to_i)
      true
    end
    return unless encerrou

    # Não foi o cliente que desligou: a linha diz que ninguém pôde atender (segundos de espera, ou true sem a marca).
    esperou = desde ? [Time.zone.now.to_i - desde.to_i, 0].max : true
    Waha::Ligacoes::LinhaDaConversa.atualizar!(call.inbox, call.provider_call_id, 'ended',
                                               { 'sem_ninguem' => esperou, 'duracao' => call.duration_seconds })
  end

  def encerrar_no_motor(call, motor)
    motor.encerrar(call.provider_call_id)
  rescue Waha::Client::Error => e
    Rails.logger.warn("[waha calls] ligação #{call.id}: encerrar sem ninguém no motor (#{e.class})")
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
