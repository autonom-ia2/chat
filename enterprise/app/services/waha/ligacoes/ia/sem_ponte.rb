# A ligação da agente de IA que ficou sem a ponte de voz (#3606 V8): o processo da ponte morreu (máquina caiu, memória
# acabou) com a ligação em curso, e o `ensure` da Ponte não rodou. Sem isto, o cliente ficaria numa linha muda e o
# registro "em ligação com Bia" para sempre. A varredura roda a cada minuto (FimDoToqueJob): a ligação da agente, em
# curso há mais que PRAZO e sem sinal de vida (SinalDeVida), é encerrada no motor, fecha como "caiu" e vai para o fim
# ruim (o cliente recebe como seguir por escrito, a equipe fica sabendo). Só a da agente: a de uma pessoa da equipe, ou
# a que uma pessoa assumiu, não passa pela ponte.
module Waha::Ligacoes::Ia::SemPonte
  # O primeiro sinal sai logo depois de atender; até lá a ligação não é varrida.
  PRAZO = 30.seconds
  MARCA = Waha::Ligacoes::Ia::Atendimento::MARCA

  module_function

  def varrer
    Call.waha.where(status: Waha::Ligacoes::Ia::Atendimento::EM_CURSO, accepted_by_agent_id: nil)
        .where("calls.meta ->> '#{MARCA}' IS NOT NULL").where(calls: { started_at: ...PRAZO.ago })
        .find_each { |call| encerrar(call) unless Waha::Ligacoes::Ia::SinalDeVida.vivo?(call.id) }
  end

  def encerrar(call)
    agent = Autonomia::Agents::Agent.find_by(id: call.meta[MARCA], account_id: call.account_id)
    return Rails.logger.error("[voz] sem ponte: agente #{call.meta[MARCA]} não existe call=#{call.id}") if agent.nil?

    Rails.logger.warn("[voz] sem ponte: encerrando call=#{call.id}")
    ligacao = Waha::Ligacoes::Ia::Ligacao.new(call, agent, nil)
    ligacao.fim_ruim(:ponte_parou) if ligacao.desligar(Waha::Ligacoes::Ia::Ponte::CAIU)
  rescue StandardError => e
    Rails.logger.error("[voz] sem ponte: encerrar falhou call=#{call.id} #{e.class}")
    ChatwootExceptionTracker.new(e, account: call.account).capture_exception
  end
end
