# Cuidar dos comentários (#3489): o privado do agente que o dono pediu num comentário, fora da requisição. Ler o comentário
# na Meta, a IA escrever e a entrega do caminho levam segundos. Só ids nos argumentos (Comentario#para_o_job): o Sidekiq os guarda
# em claro no Redis.
#
# A Meta que não responde à leitura tenta de novo poucas vezes. Esgotado, o comentário continua como estava, com o botão, e o dono
# pode pedir outra vez. O pedido já soltou o que reservou (CuidarPeloDono, antes de levantar o erro): aqui só se marca que o
# pedido acabou (a tela passa a dizer que não deu para mandar, em vez de esperar) e vai uma linha ao log. O envio em si não
# repete (o privado é uma linha só por comentário).
class Crm::MetaAds::ComentariosIa::MandarPrivadoJob < ApplicationJob
  queue_as :medium

  TENTATIVAS = 3

  retry_on Crm::MetaAds::ComentariosIa::Rede::Indisponivel, wait: 30.seconds, attempts: TENTATIVAS do |job, erro|
    comentario = Crm::MetaAds::ComentariosIa::Comentario.new(**job.arguments.first.symbolize_keys)
    Crm::MetaAds::ComentariosIa::Registro.tentou_pelo_dono!(comentario, enviou: false)
    soltar_a_trava(comentario)
    Rails.logger.warn("[comentarios_ia] #{erro.class.name} em #{TENTATIVAS} tentativas, privado do dono não saiu: " \
                      "account=#{comentario.account_id} network=#{comentario.network} comment=#{comentario.comment_id}")
  end

  # O pedido acabou (saiu, foi recusado ou esgotou as tentativas): quem pediu pode tocar de novo na hora.
  def self.soltar_a_trava(comentario)
    Crm::MetaAds::ComentariosIa::TravaDoPrivado.soltar(comentario.account_id, comentario.network, comentario.comment_id)
  end

  def perform(dados, care_id)
    comentario = Crm::MetaAds::ComentariosIa::Comentario.new(**dados.symbolize_keys)
    Crm::MetaAds::ComentariosIa::CuidarPeloDono.new(comentario, care_id: care_id).call
    self.class.soltar_a_trava(comentario)
  end
end
