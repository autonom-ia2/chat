# A pessoa abriu o link do Direct de uma caixa e já tinha conversa (#4012). Fora do webhook, que não espera por nós.
class Instagram::Portas::AbriuOLinkJob < ApplicationJob
  queue_as :default

  def perform(porta_id, pessoa)
    porta = Instagram::Porta.find_by(id: porta_id)
    return if porta.nil? || pessoa.blank? || !Instagram::Portas::Perguntas.ligada?(porta.account)

    Instagram::Portas::Chegada.abriu!(porta, pessoa)
  end
end
