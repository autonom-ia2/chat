# A ligação da agente de IA que a ponte de voz não levou até o fim (#3606 V8). Roda a cada minuto (SemPonteJob). Dois
# casos, os dois vão para o fim ruim (o cliente recebe como seguir por escrito, a equipe fica sabendo), uma vez por
# ligação (a marca do FimRuim):
#
# 1. Em curso e sem sinal de vida (SinalDeVida): o processo da ponte morreu (máquina caiu, memória acabou) e o `ensure`
#    da Ponte não rodou. O cliente estaria numa linha muda: a ligação é encerrada no motor e fecha como "caiu".
# 2. Encerrada há pouco pelo motor e sem a ponte ter tratado o fim: o cliente desligou a linha muda antes da varredura
#    (sem a marca Ligacao::PONTE_FIM, a ponte morreu antes), ou o motor encerrou por falha (Status::CAIU) com a ponte de
#    pé, que só viu "a ligação acabou". A FOLGA dá à ponte viva o tempo de ver o fim e marcar (ela espera o motor por até
#    30 s).
#
# Só a ligação da agente: a de uma pessoa da equipe, ou a que uma pessoa assumiu, não passa pela ponte.
module Waha::Ligacoes::Ia::SemPonte
  # O primeiro sinal sai logo depois de atender; até lá a ligação não é varrida.
  PRAZO = 30.seconds
  FOLGA = 45.seconds
  JANELA = 10.minutes
  MARCA = Waha::Ligacoes::Ia::Atendimento::MARCA
  CAIU = Waha::Ligacoes::Ia::Ponte::CAIU

  module_function

  def varrer
    da_agente.where(status: Waha::Ligacoes::Ia::Atendimento::EM_CURSO).where(calls: { started_at: ...PRAZO.ago })
             .find_each { |call| sem_sinal(call) unless Waha::Ligacoes::Ia::SinalDeVida.vivo?(call.id) }
    encerradas_sem_fim.find_each { |call| fim_que_faltou(call) }
  end

  def da_agente
    Call.waha.where(accepted_by_agent_id: nil).where("calls.meta ->> '#{MARCA}' IS NOT NULL")
  end

  def encerradas_sem_fim
    agora = Time.zone.now.to_i
    da_agente.where(status: Call::TERMINAL_STATUSES)
             .where("calls.meta ->> '#{Waha::Ligacoes::Ia::FimRuim::MARCA}' IS NULL")
             .where("(calls.meta ->> 'ended_at')::bigint BETWEEN ? AND ?", agora - JANELA.to_i, agora - FOLGA.to_i)
  end

  def sem_sinal(call)
    tratar(call) do |ligacao|
      Rails.logger.warn("[voz] sem ponte: encerrando call=#{call.id}")
      ligacao.fim_ruim(:ponte_parou) if ligacao.desligar(CAIU)
    end
  end

  def fim_que_faltou(call)
    motivo = if !call.meta[Waha::Ligacoes::Ia::Ligacao::PONTE_FIM] then :ponte_parou
             elsif Waha::Ligacoes::Status::CAIU.include?(call.end_reason) then :motor_sumiu
             end
    return if motivo.nil?

    tratar(call) do |ligacao|
      Rails.logger.warn("[voz] sem ponte: fim que faltou call=#{call.id} motivo=#{motivo}")
      ligacao.fim_ruim(motivo)
    end
  end

  # Uma ligação que falha não para a varredura das outras.
  def tratar(call)
    agent = Autonomia::Agents::Agent.find_by(id: call.meta[MARCA], account_id: call.account_id)
    return Rails.logger.error("[voz] sem ponte: agente #{call.meta[MARCA]} não existe call=#{call.id}") if agent.nil?

    yield Waha::Ligacoes::Ia::Ligacao.new(call, agent, nil)
  rescue StandardError => e
    Rails.logger.error("[voz] sem ponte: falhou call=#{call.id} #{e.class}")
    ChatwootExceptionTracker.new(e, account: call.account).capture_exception
  end
end
