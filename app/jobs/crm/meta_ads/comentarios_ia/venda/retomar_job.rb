# Vender na conversa (#4010): de 10 em 10 minutos, quem quis comprar e não deixou o WhatsApp, antes de o prazo do Direct acabar
# (Venda::Retomada). Sem argumento, acha e enfileira; com uma linha, cuida dela. Sem conta com a chave ligada, sai na primeira consulta.
class Crm::MetaAds::ComentariosIa::Venda::RetomarJob < ApplicationJob
  queue_as :scheduled_jobs

  RETOMADA = Crm::MetaAds::ComentariosIa::Venda::Retomada

  def perform(sale_id = nil)
    return varrer if sale_id.nil?

    sale = Crm::MetaAdsCommentSale.find_by(id: sale_id)
    retomar(RETOMADA.new(sale)) if sale
  end

  private

  def varrer
    RETOMADA.pendentes.find_each { |sale| self.class.set(queue: :medium).perform_later(sale.id) if RETOMADA.new(sale).cabe? }
  end

  # Calar por decisão da atendente (`sinal`) gasta a vez. Qualquer outra parada a devolve.
  def retomar(retomada)
    agent_inbox = retomada.tomar!
    return if agent_inbox.nil?

    resultado = Crm::MetaAds::ComentariosIa::Venda::PedirONumero.new(retomada: retomada, agent_inbox: agent_inbox).perform
    retomada.devolver! unless resultado.status == :replied || resultado.error == 'sinal'
    Rails.logger.info("[comentarios_ia] venda_retomou sale=#{retomada.sale.id} status=#{resultado.status} motivo=#{resultado.error}")
  end
end
