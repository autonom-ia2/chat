# O ARQUIVO QUE NÃO SAIU NO FECHO E AINDA PODE SAIR (#3478).
#
# A cotação fecha com os preços guardados e sem o comparativo quando o gerador de PDF do portal falha na hora do
# fecho: o cliente ouve "os valores estão comigo" e fica sem o arquivo. Em chat#585 o mesmo PDF saiu quando
# pedido de novo minutos depois, e em 07/12/2026 três de doze cotações da semana fecharam assim. Este job pede
# o arquivo de novo, espaçado e com teto, e o publica na conversa quando sai.
#
# QUEM DECIDE O QUE VALE ENTREGAR É A FERRAMENTA (`reentrega_tardia?`, `entregas_tardias`), como no
# encerramento. O job só agenda, publica e para: sem trabalho pendente, execução morta (supersedida,
# descartada ou barrada) ou sem agente, não faz nada. O publicador reconfere a autorização sob o lock, então
# conversa que mudou de dono não recebe o arquivo (`AutorizacaoDaExecucao`).
#
# SEM TEXTO AO CLIENTE: o arquivo sai sem legenda, como o comparativo do fecho. A identidade do arquivo
# (`EntregaPublicada`) impede o segundo PDF quando uma tentativa anterior já foi aceita.
class Autonomia::Agents::Tools::EntregaTardiaJob < ApplicationJob
  queue_as :medium

  # As esperas antes de cada tentativa, a partir do fecho. Três: o portal que não gerou em 5 minutos pode
  # gerar em 20; depois de uma hora o cliente já seguiu em frente.
  ESPERAS = [5.minutes, 15.minutes, 45.minutes].freeze

  AsyncConfig = ::Autonomia::Agents::Tools::AsyncConfig

  # Agenda a tentativa `tentativa` (0 é a primeira). Passou do teto, não agenda nada.
  def self.agendar(run, tentativa = 0)
    espera = ESPERAS[tentativa]
    return if espera.nil?

    set(wait: espera).perform_later(run.id, tentativa)
  end

  def perform(run_id, tentativa = 0)
    run = ::Autonomia::Agents::ToolRun.find_by(id: run_id)
    return if run.blank? || run.dead? || run.agent.blank?

    ferramenta = montar(run)
    return if ferramenta.nil?

    handle = run.handle.to_h.except(*::Autonomia::Agents::Tools::AsyncRunJob::MARCAS)
    return unless ferramenta.reentrega_tardia?(handle)

    entregas = Array(ferramenta.entregas_tardias(handle))
    entregas.each { |entrega| publicar(run, entrega) }
    self.class.agendar(run, tentativa + 1) if entregas.empty?
  end

  private

  def montar(run)
    native = ::Autonomia::Agents::Tools::Registry.find(run.slug)
    native&.new(agent: run.agent, params: run.arguments, run: run)
  end

  # Publica SEM esperar a cadeia do turno (a daquele turno morreu há muito) e re-agenda a adiada, como o
  # varredor (`ReapStaleRunsJob#publicar_forcado`). O aceite fica registrado na linha.
  def publicar(run, entrega)
    resultado = ::Autonomia::Agents::Tools::EntregaAceita.registrar(
      run, entrega, ::Autonomia::Agents::Tools::AsyncPublisher.new(run: run).publish!(entrega)
    )
    return unless resultado.deferred?

    ::Autonomia::Agents::Tools::AsyncPublishJob.set(wait: AsyncConfig::PUBLISH_DEFER_SECONDS.seconds)
                                               .perform_later(run.id, resultado.adiada || entrega, AsyncConfig::MAX_PUBLISH_DEFERRALS)
  end
end
