# Vender na conversa (#4010): a pessoa ficou sem resposta (a IA falhou, ou não se sabe de qual dos produtos ela fala). A equipe é
# avisada como de um preço que a atendente não sabe, pela mensagem, sem linha de venda: ninguém escolhe um produto por ela.
class Crm::MetaAds::ComentariosIa::Venda::SemRespostaJob < ApplicationJob
  queue_as :medium

  def perform(message_id)
    message = Message.find_by(id: message_id)
    return if message.nil?

    aceitos = Crm::MetaAds::ComentariosIa::Venda::Avisar.da_mensagem(message, 'price')
    Rails.logger.info("[comentarios_ia] venda_avisou_sem_produto message=#{message.id} aceitos=#{aceitos}")
  end
end
