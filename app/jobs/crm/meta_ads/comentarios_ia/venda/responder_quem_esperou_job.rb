# Vender na conversa (#4010): a atendente voltou ao Direct, e quem escreveu enquanto não havia ninguém é respondido (Venda::DeVolta).
class Crm::MetaAds::ComentariosIa::Venda::ResponderQuemEsperouJob < ApplicationJob
  queue_as :medium

  def perform(inbox_id)
    inbox = Inbox.find_by(id: inbox_id)
    return unless inbox && Crm::MetaAds::ComentariosIa::Venda::Ativa.ligada?(inbox.account)

    quantas = Crm::MetaAds::ComentariosIa::Venda::DeVolta.responder_quem_esperou(inbox)
    Rails.logger.info("[comentarios_ia] venda_de_volta inbox=#{inbox.id} respondidas=#{quantas}")
  end
end
