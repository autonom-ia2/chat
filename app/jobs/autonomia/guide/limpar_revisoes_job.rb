# Apaga as revisões de conversas do Guia com mais de 30 dias (#4085), de qualquer pessoa, inclusive de quem já saiu da
# conta. A que ainda está lendo espera: sai na limpeza seguinte ao fim dela.
class Autonomia::Guide::LimparRevisoesJob < ApplicationJob
  queue_as :scheduled_jobs

  def perform
    ::Autonomia::Guide::Revisao.vencidas.in_batches(of: 500, &:delete_all)
  end
end
