# Cuidar dos comentários (#3489): o privado do agente que o dono pediu num comentário, fora da requisição. Ler o comentário
# na Meta, a IA escrever e a entrega do caminho levam segundos. Só ids nos argumentos (Comentario#para_o_job): o Sidekiq os guarda
# em claro no Redis.
#
# A Meta que não responde à leitura tenta de novo poucas vezes. Esgotado, nada foi gravado: o comentário continua como estava,
# com o botão, e o dono pode pedir outra vez. O envio em si não repete (o privado é uma linha só por comentário).
class Crm::MetaAds::ComentariosIa::MandarPrivadoJob < ApplicationJob
  queue_as :medium

  TENTATIVAS = 3

  retry_on Crm::MetaAds::ComentariosIa::Rede::Indisponivel, wait: 30.seconds, attempts: TENTATIVAS do |job, erro|
    dados = job.arguments.first
    Rails.logger.warn("[comentarios_ia] #{erro.class.name} em #{TENTATIVAS} tentativas, privado do dono não saiu: " \
                      "account=#{dados['account_id']} network=#{dados['network']} comment=#{dados['comment_id']}")
  end

  def perform(dados)
    Crm::MetaAds::ComentariosIa::CuidarPeloDono.new(Crm::MetaAds::ComentariosIa::Comentario.new(**dados.symbolize_keys)).call
  end
end
