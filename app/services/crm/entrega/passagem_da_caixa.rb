# Quando o agente avisa "vou chamar alguém", a conversa desta caixa chega mesmo a uma pessoa? (#4229) As telas do agente só
# prometem a passagem quando a resposta é sim.
#
# É sim quando a conversa ganha card num funil (Crm::Conversations::FunilDaCaixa, ou a IA de assunto em Automática, que
# escolhe um dos funis da caixa), a IA do funil está ligada, a passagem está ligada na etapa de entrada e alguém cuida desse
# funil na caixa (Crm::Entrega::QuemCuida). As mesmas condições de Crm::Ai::AvaliacaoDepoisDaFala, antes de haver conversa.
class Crm::Entrega::PassagemDaCaixa
  attr_reader :inbox

  def initialize(inbox)
    @inbox = inbox
  end

  def acontece?
    vinculos.any? && vinculos.all? { |vinculo| passa?(vinculo) }
  end

  # Os funis (Crm::PipelineInbox) em que a conversa desta caixa pode ganhar card sozinha.
  def vinculos
    @vinculos ||= [Crm::Conversations::FunilDaCaixa.vinculo(account: account, inbox_id: inbox.id)].compact.presence || pelo_assunto
  end

  def passa?(vinculo)
    Crm::Ai::Config.pipeline_ai_enabled?(vinculo.pipeline) && regra(vinculo)[:enabled] && quem_cuida(vinculo.pipeline_id).any?
  end

  # A regra de passagem que vale quando a conversa entra no funil.
  def regra(vinculo)
    Crm::Ai::Config.handoff_settings(Crm::Conversations::FunilDaCaixa.entrada(vinculo), vinculo.pipeline)
  end

  def quem_cuida(pipeline_id)
    @quem_cuida ||= {}
    @quem_cuida[pipeline_id] ||= Crm::Entrega::QuemCuida.na_caixa(inbox: inbox, pipeline_id: pipeline_id)
  end

  private

  def account = inbox.account

  # Caixa de vários funis: nenhum card nasce num funil fixo, e a IA de assunto escolhe entre os que têm a IA ligada.
  def pelo_assunto
    return [] unless account.crm_inbox_settings.subject_ai_auto.exists?(inbox_id: inbox.id, crm_enabled: true)

    account.crm_pipeline_inboxes.includes(:pipeline, :default_stage).joins(:pipeline).merge(Crm::Pipeline.active)
           .where(inbox_id: inbox.id).order('crm_pipelines.position ASC, crm_pipeline_inboxes.id ASC')
           .select { |vinculo| Crm::Subjects.ia_do_funil?(vinculo.pipeline) }
  end
end
