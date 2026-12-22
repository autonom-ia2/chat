# A pessoa abriu o link do Direct de uma caixa e já tinha conversa (#4012). Fora do webhook, que não espera por nós.
class Instagram::Portas::AbriuOLinkJob < ApplicationJob
  queue_as :default

  # clicado_em: a hora do clique que a Meta mandou, em segundos; nil quando não veio.
  def perform(porta_id, pessoa, clicado_em = nil)
    porta = Instagram::Porta.find_by(id: porta_id)
    return if porta.nil? || pessoa.blank? || !Instagram::Portas::Perguntas.ligada?(porta.account)

    Instagram::Portas::Chegada.abriu!(porta, pessoa, hora: clicado_em ? Time.zone.at(clicado_em) : Time.current)
  end
end
