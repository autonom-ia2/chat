# A cada minuto, retoma o pedido ao Guia que ficou sem ninguém cuidando (#4083, 1.5): o processo morreu no meio da
# resposta (deploy, falta de memória). As regras estão em `Autonomia::Guide::Retomada`.
class Autonomia::Guide::PedidosVigiaJob < ApplicationJob
  queue_as :scheduled_jobs

  def perform
    ::Autonomia::Guide::Retomada.retomar_perdidos
  end
end
