# A conversa vai da equipe para o agente que tinha passado a pergunta (#4148), e volta para a mesma pessoa se ele não responde.
#
# É a atribuição de quem resolveu (Conversations::AssignmentService), e não a passagem para a IA (Agents::PassarParaIa): a passagem abriria
# um turno dela, e o cliente receberia duas respostas.
class Carteira::ComAEquipe::Devolver
  # Quem estava com a conversa, enquanto o agente tenta responder.
  PESSOA = 'carteira:com_a_equipe:pessoa:%<origem>s'.freeze
  OPERATE = Autonomia::Agents::Operate

  def initialize(conversa, registro)
    @conversa = conversa
    @registro = registro
  end

  # -> o vínculo do agente que vai responder, ou nil. desde: quando o cliente perguntou.
  def call(desde:)
    do_agente = Autonomia::Agents::AgentInbox.kept.find_by(inbox_id: @conversa.inbox_id, account_id: @conversa.account_id,
                                                           autonomia_agent_id: @registro.autonomia_agent_id)
    return if do_agente.nil? || !consulta_os_seguros?(do_agente)

    com_ele = OPERATE.eligible_agent_inbox(@conversa.reload, iniciado_em: desde)
    return com_ele if com_ele&.id == do_agente.id && !@conversa.awaiting_person?

    entregar(do_agente)
    OPERATE.eligible_agent_inbox(@conversa.reload, iniciado_em: desde)
  end

  # chamar: se ninguém estava com a conversa, a equipe da caixa é avisada na hora.
  def voltar_para_a_equipe(chamar: false)
    devolver_a_quem_estava
    chamar_a_equipe if chamar
  end

  # Quem estava com a conversa a recebe de volta (0: ninguém, e ela espera uma pessoa).
  def de_alguem? = Redis::Alfred.get(chave).present?

  private

  def devolver_a_quem_estava
    guardada = Redis::Alfred.get(chave)
    return if guardada.nil? || @conversa.assignee_id.present? || @conversa.resolved?

    Redis::Alfred.delete(chave)
    return @conversa.bot_handoff! if guardada.to_i.zero?

    Conversations::AssignmentService.new(conversation: @conversa, assignee_id: guardada.to_i).perform
  end

  def chamar_a_equipe
    return if @conversa.resolved? || @conversa.assignee_id.present? || @conversa.awaiting_person? || @conversa.ai_assignee_id.nil?

    @conversa.bot_handoff!
  end

  def consulta_os_seguros?(vinculo)
    Array(vinculo.agent.ferramentas_nativas).include?(Autonomia::Agents::Tools::Native::SegurosDoCliente::SLUG)
  end

  # A conversa encerrada, ou que outra pessoa assumiu depois do toque, fica como está.
  def entregar(vinculo)
    @conversa.with_lock do
      next if @conversa.resolved? || outra_pessoa_assumiu?

      Redis::Alfred.set(chave, @conversa.assignee_id.to_i, ex: 7.days.to_i)
      Conversations::AssignmentService.new(conversation: @conversa, assignee_id: vinculo.agent_bot_id, assignee_type: 'AgentBot').perform
    end
  end

  # `com`: quem estava com ela no toque (0: ninguém). `user`: quem tocou. `chamou`: quem mandou o modelo de mensagem que o trouxe de volta.
  def outra_pessoa_assumiu?
    @conversa.assignee_id.present? && @registro.metadata.values_at('com', 'user', 'chamou').exclude?(@conversa.assignee_id)
  end

  def chave = format(PESSOA, origem: @registro.metadata['origem'])
end
