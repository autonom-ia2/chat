# O turno do agente depois que a equipe resolveu (#4148): o turno de evento (`ResponderAoEvento`), com um evento sem execução.
class Carteira::ComAEquipe::Responder < Autonomia::Agents::Operate::ResponderAoEvento
  private

  def iniciado_em = @evento.pedida_em

  # Conferido de novo na hora de postar: alguém pode ter respondido enquanto a IA escrevia.
  def still_eligible? = super && @evento.motivo_para_calar(@conversation).nil?

  def delivery
    @delivery ||= ::Autonomia::Agents::Tools::Delivery.new(conversation: @conversation, agent_inbox: @agent_inbox,
                                                           evento: @evento.tipo, marca_do_evento: @evento.marca)
  end

  def chave_do_evento = Carteira::ComAEquipe::Evento::CHAVE
end
