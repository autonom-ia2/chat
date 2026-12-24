# O turno do agente depois que a equipe resolveu (#4148): o turno de evento (`ResponderAoEvento`), com um evento sem execução e a nota do
# sistema no contexto do turno (`VoltaDoSeguro`).
class Carteira::ComAEquipe::Responder < Autonomia::Agents::Operate::ResponderAoEvento
  include Autonomia::Agents::Operate::VoltaDoSeguro

  DA_MENSAGEM = Carteira::ComAEquipe::Evento::FALA_DO_TURNO['mensagem']

  private

  def iniciado_em = @evento.pedida_em

  # Conferido de novo na hora de postar: alguém pode ter respondido enquanto a IA escrevia.
  def still_eligible? = super && @evento.motivo_para_calar(@conversation).nil?

  # O cliente já ouviu que a equipe ia ver: ouvir de novo não é resposta.
  def desfechos_aceitos = [Desfecho::RESPONDEU]

  def delivery
    @delivery ||= ::Autonomia::Agents::Tools::Delivery.new(conversation: @conversation, agent_inbox: @agent_inbox,
                                                           evento: @evento.tipo, marca_do_evento: @evento.marca)
  end

  def chave_do_evento = Carteira::ComAEquipe::Evento::CHAVE

  # Com a marca da mensagem que o trouxe de volta, o turno dela (Operate::ReplyJob) não fala outra vez.
  def com_interacao(...)
    content, formato = super
    [content, @evento.retomada? ? formato.merge(DA_MENSAGEM => last_incoming_message&.id).compact : formato]
  end
end
