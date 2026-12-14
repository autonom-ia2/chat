# Grava o nome de quem foi marcado numa mensagem de grupo que chegou do WhatsApp (#3329). Ver Waha::MarcacaoRecebida.
# As tentativas são só para esperar a busca de outra mensagem do mesmo grupo. Acabaram: a mensagem fica com o número.
class Waha::MarcacaoRecebidaJob < ApplicationJob
  queue_as :default

  retry_on Waha::MarcacaoRecebida::SemVaga, wait: 10.seconds, attempts: 4 do |job, _error|
    Rails.logger.info("[waha] marcação recebida: sem vaga message=#{job.arguments.first}")
  end

  def perform(message_id)
    message = Message.find_by(id: message_id)
    Waha::MarcacaoRecebida.new(message).gravar if message
  end
end
