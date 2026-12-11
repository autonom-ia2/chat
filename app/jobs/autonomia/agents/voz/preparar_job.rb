# Prepara a versão de voz da instrução de um agente (Autonomia::Agents::Voz::Preparo, #3729), em sombra. Confere de novo
# na hora de rodar: o agente ainda prepara, a instrução ainda é a do hash enfileirado (o dono pode ter salvo de novo na
# espera, e o job do hash novo é outro), ainda não há versão dela e o agente não passou do teto do dia.
#
# Provedor fora do ar: no máximo 2 novas tentativas. Esgotado, só o log e o rastreador, sem versão gravada: a trava do
# hash (Preparo::TRAVA) segura uma nova tentativa por umas horas, e a ligação segue com a composição de hoje. Sem a
# chave de IA da conta: só o log.
class Autonomia::Agents::Voz::PrepararJob < ApplicationJob
  queue_as :low

  retry_on Crm::Ai::ResponsesClient::Error, wait: 1.minute, attempts: 3 do |job, erro|
    Rails.logger.error("[voz][preparo] desistiu agent=#{job.arguments.first} erro=#{erro.class}")
    ChatwootExceptionTracker.new(erro).capture_exception
  end

  discard_on Autonomia::Agents::Voz::Preparo::SemChave do |job, _erro|
    Rails.logger.warn("[voz][preparo] sem_chave agent=#{job.arguments.first}")
  end

  def perform(agent_id, hash)
    preparo = Autonomia::Agents::Voz::Preparo
    agent = Autonomia::Agents::Agent.find_by(id: agent_id)
    return unless agent && preparo.prepara?(agent) && preparo.hash_de(preparo.fonte(agent)) == hash
    return if agent.voice_versions.exists?(source_hash: hash)
    return Rails.logger.warn("[voz][preparo] teto_do_dia agent=#{agent.id}") if preparo.passou_do_teto?(agent)

    preparo.new(agent).perform
  end
end
