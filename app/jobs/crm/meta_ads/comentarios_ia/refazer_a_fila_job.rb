# IA cuida dos comentários (#4010): refaz, a partir do banco, a fila do limite por hora que o Redis perdeu (RefazerAFila).
class Crm::MetaAds::ComentariosIa::RefazerAFilaJob < ApplicationJob
  queue_as :low

  def perform
    Crm::MetaAds::ComentariosIa::RefazerAFila.new.call
  end
end
