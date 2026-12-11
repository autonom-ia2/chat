# Prepara a versão de voz da instrução de um agente (Autonomia::Agents::Voz::Preparo, #3729), em sombra. Confere de novo
# na hora de rodar: o agente ainda prepara, a instrução ainda é a do hash enfileirado (o dono pode ter salvo de novo na
# espera, e o job do hash novo é outro), ainda não há versão dela e o agente não passou do teto do dia.
#
# Falha passageira do provedor (rede, tempo, 429, 5xx): uma nova tentativa. Falha que não passa sozinha (chave
# recusada, sem crédito) e a esgotada: só o log e o rastreador, sem versão gravada, e a trava do hash (Preparo::TRAVA)
# segura uma nova tentativa por umas horas. Sem a chave de IA da conta, com a instrução já mudada ou com o agente que
# deixou de preparar (desligado, sem o Live): o job não prepara e solta a trava, para o hash poder voltar. O teto do dia
# conta cada preparação começada, deu certo ou não.
class Autonomia::Agents::Voz::PrepararJob < ApplicationJob
  queue_as :low

  class Passageira < StandardError; end

  retry_on Passageira, wait: 1.minute, attempts: 2 do |job, erro|
    desistir(job, erro)
  end

  discard_on Crm::Ai::ResponsesClient::Error do |job, erro|
    desistir(job, erro)
  end

  discard_on Autonomia::Agents::Voz::Preparo::SemChave do |job, _erro|
    Rails.logger.warn("[voz][preparo] sem_chave agent=#{job.arguments.first}")
    Autonomia::Agents::Voz::Preparo.soltar(*job.arguments)
  end

  def perform(agent_id, hash)
    preparo = Autonomia::Agents::Voz::Preparo
    agent = Autonomia::Agents::Agent.find_by(id: agent_id)
    return preparo.soltar(agent_id, hash) unless agent && preparo.prepara?(agent) && preparo.hash_de(preparo.fonte(agent)) == hash
    return if agent.voice_versions.exists?(source_hash: hash)
    return Rails.logger.warn("[voz][preparo] teto_do_dia agent=#{agent.id}") if preparo.passou_do_teto?(agent)

    preparar(preparo.new(agent))
  end

  def self.desistir(job, erro)
    Rails.logger.error("[voz][preparo] desistiu agent=#{job.arguments.first} erro=#{(erro.cause || erro).class} #{erro.message.truncate(200)}")
    ChatwootExceptionTracker.new(erro).capture_exception
  end

  private

  def preparar(instancia)
    instancia.perform
  rescue Crm::Ai::ResponsesClient::Error => e
    raise Passageira, e.message if e.passageira? && !e.sem_credito?

    raise
  end
end
