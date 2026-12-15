# O aviso no sino da Prospecção (#3912 PR 4): de hora em hora (config/schedule.yml), como o da Cotação, porque o dia vira
# no fuso de cada conta. Cada plano avisa uma vez por virada (Autonomia::Prospecting::AvisoDoPlano).
class Autonomia::Prospecting::AvisoDoPlanoJob < ApplicationJob
  queue_as :scheduled_jobs

  def perform
    Autonomia::Prospecting::AvisoDoPlano.avisar_todos
  end
end
