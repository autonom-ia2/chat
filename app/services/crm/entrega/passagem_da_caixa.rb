# Quando o agente avisa "vou chamar alguém", a conversa desta caixa chega mesmo a uma pessoa? (#4229) As telas do agente só
# prometem a passagem quando a resposta é sim.
#
# É sim quando a conversa ganha card num funil, a IA do funil está ligada, a passagem está ligada na etapa de entrada e
# alguém cuida desse funil na caixa (Crm::Entrega::QuemCuida). As mesmas condições de Crm::Ai::AvaliacaoDepoisDaFala, antes
# de haver conversa. Etapa mais adiante com a passagem desligada é escolha da conta, e não conta aqui.
#
# `agente`: quem atende. O da equipe (papel `area`) fala com as conversas dos funis de que ele cuida (Crm::InboxAiAgent), e
# não com as do funil em que a caixa cria o card.
class Crm::Entrega::PassagemDaCaixa
  # Um funil em que a conversa pode cair, e a etapa por onde ela entra.
  Entrada = Struct.new(:pipeline, :etapa)

  attr_reader :inbox

  # Neste funil, o aviso do agente chama alguém? A IA do funil ligada e a passagem ligada na etapa.
  def self.ligada?(funil, etapa)
    Crm::Ai::Config.pipeline_ai_enabled?(funil) && Crm::Ai::Config.handoff_settings(etapa, funil)[:enabled] == true
  end

  def initialize(inbox, agente: nil)
    @inbox = inbox
    @agente = agente
  end

  def acontece?
    entradas.any? && entradas.all? { |entrada| passa?(entrada) }
  end

  def entradas
    @entradas ||= da_area.presence || do_card.presence || pelo_assunto
  end

  # A regra de passagem que vale quando a conversa entra no funil.
  def regra(entrada)
    Crm::Ai::Config.handoff_settings(entrada.etapa, entrada.pipeline)
  end

  # pipeline_id nil: a conversa sem card.
  def quem_cuida(pipeline_id)
    @quem_cuida ||= {}
    @quem_cuida[pipeline_id] ||= Crm::Entrega::QuemCuida.na_caixa(inbox: inbox, pipeline_id: pipeline_id)
  end

  # Mudar quem recebe num destes funis muda também para as conversas desta caixa? Conta o funil com a IA desligada: a escolha
  # a religa.
  def alcanca?(funis)
    caem_em = do_card.map(&:pipeline) + (assunto_automatico? ? da_caixa.to_a : [])
    return true if caem_em.intersect?(funis)

    crm_ligado? && Crm::Ai::Config.areas_ligadas?(account) && da_caixa.where(id: funis.map(&:id)).exists?(id: com_agente_da_equipe)
  end

  private

  def account = inbox.account

  def passa?(entrada)
    return false if entrada.etapa.nil? # funil sem etapa: o card não nasce

    self.class.ligada?(entrada.pipeline, entrada.etapa) && quem_cuida(entrada.pipeline.id).any?
  end

  # Também com a IA do funil desligada: é o funil dele, e a escolha feita na página dele não pode cair no de outro agente.
  def da_area
    return [] if Crm::Ai::Config.agent_inbox_for(inbox: inbox, agent: @agente).nil?
    return [] unless crm_ligado?

    da_caixa.where(id: com_agente_da_equipe(@agente.id)).map { |funil| pela_primeira_etapa(funil) }
  end

  # A linha de quem saiu do canal fica gravada, sem efeito: conta só quem ainda está nele.
  def com_agente_da_equipe(agente_id = Autonomia::Agents::AgentInbox.kept.area.where(inbox_id: inbox.id).select(:autonomia_agent_id))
    Crm::InboxAiAgent.where(inbox_id: inbox.id, autonomia_agent_id: agente_id).select(:pipeline_id)
  end

  def do_card
    vinculo = Crm::Conversations::FunilDaCaixa.vinculo(account: account, inbox_id: inbox.id)
    vinculo ? [Entrada.new(vinculo.pipeline, Crm::Conversations::FunilDaCaixa.entrada(vinculo))] : []
  end

  # Caixa de vários funis: nenhum card nasce num funil fixo, e a IA de assunto escolhe entre os que têm a IA ligada. O card
  # nasce na primeira etapa (Crm::Subjects::Acoes), e não na etapa do vínculo.
  def pelo_assunto
    return [] unless assunto_automatico?

    da_caixa.select { |funil| Crm::Subjects.ia_do_funil?(funil) }.map { |funil| pela_primeira_etapa(funil) }.select(&:etapa)
  end

  def crm_ligado? = account.crm_inbox_settings.exists?(inbox_id: inbox.id, crm_enabled: true)

  def assunto_automatico? = account.crm_inbox_settings.subject_ai_auto.exists?(inbox_id: inbox.id, crm_enabled: true)

  def da_caixa
    account.crm_pipelines.active.where(id: account.crm_pipeline_inboxes.where(inbox_id: inbox.id).select(:pipeline_id)).order(:position, :id)
  end

  def pela_primeira_etapa(funil) = Entrada.new(funil, Crm::Subjects::Etapa.primeira(funil))
end
