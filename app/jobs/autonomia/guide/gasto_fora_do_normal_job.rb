# De hora em hora, avisa quem administra a conta quando o gasto de uma pessoa com o Guia foge do normal (#4085).
class Autonomia::Guide::GastoForaDoNormalJob < ApplicationJob
  queue_as :scheduled_jobs

  # A falha numa conta não tira o aviso das outras.
  def perform
    ::Autonomia::Guide::GastoForaDoNormal.contas.find_each do |account|
      ::Autonomia::Guide::GastoForaDoNormal.new(account).avisar!
    rescue StandardError => e
      Rails.logger.error("[autonomia][guide][gasto] account=#{account.id}: #{e.class}")
    end
  end
end
