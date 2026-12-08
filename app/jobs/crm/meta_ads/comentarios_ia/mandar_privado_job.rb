# Cuidar dos comentários (#3489): o privado do agente que o dono pediu num comentário, fora da requisição. Ler o comentário
# na Meta, a IA escrever e a entrega do caminho levam segundos. Só ids nos argumentos (Comentario#para_o_job): o Sidekiq os guarda
# em claro no Redis.
#
# A Meta que não responde à leitura tenta de novo poucas vezes. Esgotado, o comentário continua como estava, com o botão, e o dono
# pode pedir outra vez: a pessoa que este comentário reservou fica livre (como no CuidarJob), e a tela, que passa a esperar, avisa que
# não deu para confirmar. O envio em si não repete (o privado é uma linha só por comentário).
class Crm::MetaAds::ComentariosIa::MandarPrivadoJob < ApplicationJob
  queue_as :medium

  TENTATIVAS = 3

  retry_on Crm::MetaAds::ComentariosIa::Rede::Indisponivel, wait: 30.seconds, attempts: TENTATIVAS do |job, erro|
    comentario = Crm::MetaAds::ComentariosIa::Comentario.new(**job.arguments.first.symbolize_keys)
    Crm::MetaAds::ComentariosIa::Registro.soltar_pessoa_do_comentario!(comentario)
    Rails.logger.warn("[comentarios_ia] #{erro.class.name} em #{TENTATIVAS} tentativas, privado do dono não saiu: " \
                      "account=#{comentario.account_id} network=#{comentario.network} comment=#{comentario.comment_id}")
  end

  def perform(dados, care_id)
    comentario = Crm::MetaAds::ComentariosIa::Comentario.new(**dados.symbolize_keys)
    Crm::MetaAds::ComentariosIa::CuidarPeloDono.new(comentario, care_id: care_id).call
  end
end
