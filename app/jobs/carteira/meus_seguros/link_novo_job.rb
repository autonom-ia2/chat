# Manda o link novo de "Meus seguros" (#4145) na conversa em que o segurado o pediu. Se não der, a conversa abre para a
# equipe: o pedido não fica sem resposta.
class Carteira::MeusSeguros::LinkNovoJob < ApplicationJob
  queue_as :high

  retry_on StandardError, wait: 5.seconds, attempts: 3 do |job, erro|
    mensagem = Message.find_by(id: job.arguments.last)
    mensagem&.conversation&.open!
    ChatwootExceptionTracker.new(erro, account: mensagem&.account).capture_exception
  end
  discard_on ActiveRecord::RecordNotFound

  def perform(link_id, mensagem_id)
    Carteira::MeusSeguros::LinkNovo.mandar!(Carteira::LinkDosSeguros.find(link_id), Message.find(mensagem_id))
  end
end
