# Vender na conversa (#4010): "Colocar de volta". Quem respondia volta ao Direct (Atendente), e quem ficou esperando é respondido na hora.
#
# Volta para a atendente só a conversa aberta, sem ninguém da equipe, em que a última palavra é da pessoa e o Direct ainda deixa escrever. A
# conversa que a atendente já tinha passado para a equipe continua com a equipe, e a que nasceu de uma reclamação também.
class Crm::MetaAds::ComentariosIa::Venda::DeVolta
  VENDA = Crm::MetaAds::ComentariosIa::Venda
  EVENTOS = Autonomia::Agents::AgentEvent
  UMA_VEZ = 2.minutes

  def initialize(inbox:, account_user:)
    @inbox = inbox
    @account_user = account_user
  end

  # mostrado: { acao:, nome: } que a tela mostrou. -> a Entrada (ComoEntra).
  def call(mostrado:)
    atendente = VENDA::Atendente.new(inbox: @inbox, account_user: @account_user, mostrado: mostrado)
    atendente.conferir!
    atendente.entrar!.tap { VENDA::ResponderQuemEsperouJob.perform_later(@inbox.id) }
  end

  def self.responder_quem_esperou(inbox)
    porta = Autonomia::Agents::QuemResponde.porta_da_caixa(inbox)
    return 0 if porta.nil?

    esperando(inbox, porta.agent_bot).count { |conversation| devolver(conversation, porta) }
  end

  # Sem robô (ela saiu do Direct) ou com o dela mesma (ela estava só parada).
  def self.esperando(inbox, robo)
    inbox.conversations.where(status: :open, assignee_id: nil, assignee_agent_bot_id: [nil, robo.id])
         .where(last_activity_at: Conversations::MessageWindowService::MESSAGING_WINDOW_24_HOURS.ago..).find_each
  end

  # Conferida e entregue na mesma trava: alguém da equipe pode entrar na conversa agora, e ela fica com quem entrou.
  def self.devolver(conversation, porta)
    pergunta = conversation.with_lock do
      sem_resposta(conversation)&.tap do
        Conversations::AssignmentService.new(conversation: conversation, assignee_id: porta.agent_bot_id, assignee_type: 'AgentBot').perform
      end
    end
    return false if pergunta.nil?

    uma_vez(pergunta, porta) { Autonomia::Agents::Operate::ReplyJob.perform_later(conversation.id, pergunta.id) }
  end

  # Dois toques, ou o job repetido: a IA é chamada uma vez por mensagem. Quem sai e volta ao Direct responde de novo: ou o vínculo é outro,
  # ou o agente parado foi religado, e a versão dele muda. O pedido que não entrou na fila não conta: o job repetido o faz. -> foi pedida?
  def self.uma_vez(pergunta, porta)
    chave = "comentarios_ia/venda/de_volta/#{pergunta.id}/#{porta.id}/#{porta.agent.cache_key_with_version}"
    # Falso é "já existe". Com o cache fora do ar vem nil, e ninguém fica sem resposta por isso.
    return false if Rails.cache.write(chave, true, unless_exist: true, expires_in: UMA_VEZ) == false

    yield
    true
  rescue StandardError
    Rails.cache.delete(chave)
    raise
  end

  # A mensagem dela que ficou sem resposta, ou nil quando a conversa é da equipe. A resposta que falhou no envio não chegou a ela.
  def self.sem_resposta(conversation)
    return if conversation.assignee_id || conversation.contact.blocked? || da_equipe?(conversation)

    ultima = conversation.messages.where(private: false, message_type: %i[incoming outgoing]).where.not(status: :failed)
                         .reorder(:created_at, :id).last
    ultima if ultima&.incoming? && Conversations::MessageWindowService.new(conversation, automatic: true).can_reply?
  end

  # Nasceu de uma reclamação, ou a atendente já a tinha passado.
  def self.da_equipe?(conversation)
    VENDA::Ativa.da_equipe?(conversation) || conversation.bot_handoff_waiting? ||
      EVENTOS.atendimentos.where(conversation_id: conversation.id).order(:id).last&.event_type.in?(EVENTOS::HANDOFF_TYPES)
  end
  private_class_method :esperando, :devolver, :uma_vez, :sem_resposta, :da_equipe?
end
