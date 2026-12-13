# O aviso no sino do Agente de Cotação (#3719 PR 4): de hora em hora (config/schedule.yml), porque o dia vira no fuso de
# cada conta. Cada plano avisa uma vez por virada (Autonomia::Insurance::AvisoDoPlano).
class Autonomia::Insurance::AvisoDoPlanoJob < ApplicationJob
  queue_as :scheduled_jobs

  def perform
    Autonomia::Insurance::AvisoDoPlano.avisar_todos
  end
end
