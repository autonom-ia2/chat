# Cuidar dos comentários (#3306): o toque no botão do privado, fora do webhook. Conferir quem segue e entregar o arquivo
# leva segundos. Só ids: os argumentos ficam em claro no Redis do Sidekiq. O caminho apagado no meio (com o cuidado ou a
# caixa) não tem o que atender.
class Crm::MetaAds::ComentariosIa::ToqueJob < ApplicationJob
  queue_as :medium

  def perform(path_id, botao = nil, mid = nil)
    path = Crm::MetaAdsCommentPath.find_by(id: path_id)
    Crm::MetaAds::ComentariosIa::Toque.new(path, botao: botao, mid: mid).call if path
  end
end
