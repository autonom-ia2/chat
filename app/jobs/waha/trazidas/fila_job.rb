# A fila das conversas a trazer (Waha::Trazidas::Fila, #3326). Sem pedido na fila, é uma consulta numa tabela pequena.
class Waha::Trazidas::FilaJob < ApplicationJob
  queue_as :scheduled_jobs

  def perform
    Waha::Trazidas::Fila.new.perform
  end
end
