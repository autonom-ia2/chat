# Arruma as conversas depois que o conector para de entregar (Waha::Trazidas::Arrumar, #3326). Se falhar, quem tenta de novo, e
# quem desiste, é a Waha::Trazidas::Fila: com as tentativas do Sidekiq somadas, rodaria várias vezes no mesmo intervalo.
class Waha::Trazidas::ArrumarJob < ApplicationJob
  sidekiq_options retry: false

  queue_as :low

  def perform(trazida_id)
    trazida = Waha::Trazida.find_by(id: trazida_id)
    Waha::Trazidas::Arrumar.new(trazida).perform if trazida
  end
end
