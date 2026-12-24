# O turno do agente depois que a equipe resolveu (#4148): o turno de evento (`ResponderAoEvento`), com um evento sem execução e a nota do
# sistema no contexto do turno (`VoltaDoSeguro`).
class Carteira::ComAEquipe::Responder < Autonomia::Agents::Operate::ResponderAoEvento
  include Autonomia::Agents::Operate::VoltaDoSeguro

  DA_MENSAGEM = Carteira::ComAEquipe::Evento::FALA_DO_TURNO['mensagem']

  # O turno inteiro. -> o agente falou, e uma parte ficou para a equipe.
  def falou_em_parte? = perform.status == :replied && @com_a_equipe == true

  # O que ainda falta no seguro, ou nil (`Motivo`).
  def falta = @delivery&.falta_no_seguro

  private

  def iniciado_em = @evento.pedida_em

  # Conferido de novo na hora de postar: alguém pode ter respondido enquanto a IA escrevia.
  def still_eligible? = super && @evento.motivo_para_calar(@conversation).nil?

  # A conversa volta para quem estava com ela (`Andar`). Se ela nunca saiu da mão do agente, a equipe é chamada como em todo turno.
  def handoff_if_signaled(result)
    @com_a_equipe = result.handoff&.dig(:should) || delivery.volta.com_a_equipe?
    return if !@com_a_equipe || Carteira::ComAEquipe::Devolver.new(@conversation, @evento.registro).de_alguem?

    super(::Autonomia::Agents::AnswerResult.new(reply: result.reply, confidence: result.confidence,
                                                handoff: { should: true, reason: result.handoff&.dig(:reason) }))
  end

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
