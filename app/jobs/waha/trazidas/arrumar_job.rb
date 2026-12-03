# Arruma as conversas depois que o conector para de entregar (Waha::Trazidas::Arrumar, #3326).
class Waha::Trazidas::ArrumarJob < ApplicationJob
  queue_as :low

  def perform(trazida_id)
    trazida = Waha::Trazida.find_by(id: trazida_id)
    Waha::Trazidas::Arrumar.new(trazida).perform if trazida
  end
end
