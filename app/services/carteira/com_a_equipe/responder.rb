# O turno do agente depois que a equipe resolveu (#4148): o turno de evento (`ResponderAoEvento`), com um evento sem execução. O aviso, que
# só o modelo lê, vai no contexto do turno: no lugar da mensagem do cliente, a regra contra quem tenta mandar no agente o recusava, e o
# cliente lia a recusa.
class Carteira::ComAEquipe::Responder < Autonomia::Agents::Operate::ResponderAoEvento
  DA_MENSAGEM = Carteira::ComAEquipe::Evento::FALA_DO_TURNO['mensagem']
  NO_LUGAR_DA_FALA = '(Responda agora a pergunta que ficou aberta.)'.freeze

  private

  def iniciado_em = @evento.pedida_em

  # Conferido de novo na hora de postar: alguém pode ter respondido enquanto a IA escrevia.
  def still_eligible? = super && @evento.motivo_para_calar(@conversation).nil?

  def query = NO_LUGAR_DA_FALA
  def contexto_do_turno_com_passagem = [super, @evento.nota_do_sistema].compact.join("\n\n")

  # A busca na base procura a pergunta que ficou parada, e não a frase acima. Sem texto (um áudio), segue com ela.
  def pergunta_da_busca(question) = @evento.pergunta.presence || question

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
