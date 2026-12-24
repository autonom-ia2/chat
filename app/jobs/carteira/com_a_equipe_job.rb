# Leva adiante o que a equipe resolveu na conversa (#4148; Carteira::ComAEquipe::Andar). O argumento é só o id do passo: CPF e nome nunca
# entram na fila. Quem para no meio não prende a tela: depois de Carteira::ComAEquipe::TETO ela oferece tentar de novo.
class Carteira::ComAEquipeJob < ApplicationJob
  queue_as :medium
  sidekiq_options retry: false

  ESPERA = Carteira::ComAEquipe::Andar::ESPERA

  def perform(registro_id)
    registro = Autonomia::Agents::AgentEvent.seguro_com_a_equipe.find_by(id: registro_id)
    return if registro.nil?

    andar = Carteira::ComAEquipe::Andar.new(registro)
    espera = andar.call
    self.class.set(wait: espera).perform_later(andar.registro.id) if espera
  end
end
