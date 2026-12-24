# Vender na conversa (#4010): o aviso de um interesse, fora do turno. Quem pede é o Operate::NaVenda, uma vez por interesse
# (Venda::Registrar). Se ela disse "não" ou alguém já a chamou antes de o job rodar, não avisa.
class Crm::MetaAds::ComentariosIa::Venda::AvisarJob < ApplicationJob
  queue_as :medium
  discard_on ActiveJob::DeserializationError

  def perform(sale_id, caso)
    sale = Crm::MetaAdsCommentSale.find_by(id: sale_id)
    return if sale.nil? || sale.contacted_at || sale[caso == 'price' ? :price_asked_at : :wants_at].nil?

    aceitos = Crm::MetaAds::ComentariosIa::Venda::Avisar.interesse(sale, caso)
    Rails.logger.info("[comentarios_ia] venda_avisou sale=#{sale.id} caso=#{caso} aceitos=#{aceitos}")
  end
end
