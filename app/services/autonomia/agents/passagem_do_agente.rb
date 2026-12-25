# O que a tela do agente diz sobre passar a conversa para uma pessoa (#4229): se isso acontece nos canais em que ele atende,
# quem recebe e quem pode ser escolhido.
#
# `passa` nil: não há o que dizer (não fala com cliente, sem canal, ou sem a IA do CRM, que é quem passa).
# `quem` nil: alguém da equipe. Sem `id`: quem recebe não é uma pessoa da lista (um agente de IA).
class Autonomia::Agents::PassagemDoAgente
  def initialize(agent:, contexto:)
    @agent = agent
    @account = agent.account
    @contexto = contexto
  end

  def leitura
    return { passa: nil, pode_escolher: false } if passa.nil?

    resposta = { passa: passa, pode_escolher: pode_escolher?, quem: quem }
    return resposta unless pode_escolher?

    resposta.merge(equipe: sem_ninguem.empty?, pessoas: pessoas.map { |user| pessoa(user) }, tambem: tambem)
  end

  def passa
    return @passa if defined?(@passa)

    @passa = calcular
  end

  def pode_escolher?
    return false if passa.nil? || !so_informa? || !@contexto[:account_user]&.permission_granted?('autonomia_manage')

    funis_alvo.all? { |funil| policy(funil).manage_ai? } && pode_completar?
  end

  # Quem já cuida de todos estes canais. O administrador também pode escolher quem cuida só de um deles, ele mesmo e, em
  # canal sem ninguém, qualquer um da conta: a pessoa entra no canal ao salvar.
  def pessoas
    @pessoas ||= administrador? ? em_ordem(equipes.flatten + [@contexto[:user]] + da_conta) : em_ordem(equipes.reduce(:&).to_a)
  end

  def inboxes = passagens.map(&:inbox)

  private

  def calcular
    return if @agent.actuation_internal? || @agent.so_comentarios? || passagens.empty?
    # Sem a chave, o próprio agente entrega a conversa à equipe (Operate::Responder#handoff_if_signaled).
    return true unless so_informa?

    passagens.all?(&:acontece?) if ia_do_crm?
  end

  def ia_do_crm?
    ::Crm::Config.enabled? && ::Crm::Ai::Config.enabled? && ::Crm::Ai::CredentialResolver.new(account: @account).configured?
  end

  def so_informa? = ::Autonomia::Agents::AgenteSoInforma.ligada?(@account)

  def passagens
    @passagens ||= ::Inbox.where(id: @agent.agent_inboxes.kept.select(:inbox_id), account_id: @account.id).order(:name, :id)
                          .map { |inbox| ::Crm::Entrega::PassagemDaCaixa.new(inbox) }
  end

  # Um destino só em todos os canais tem nome; com mais de um, é alguém da equipe.
  def quem
    return unless passa && so_informa?

    tipo, id = destino_unico
    case tipo
    when 'user' then quem_e(id)
    when 'ai_agent' then agente_de_ia(id)
    end
  end

  def destino_unico
    regras = passagens.flat_map { |passagem| passagem.vinculos.map { |vinculo| passagem.regra(vinculo) } }
    destinos = regras.map { |regra| [regra[:pool_type], regra[:pool_id]] }.uniq
    destinos.first if destinos.one?
  end

  # Quem saiu dos canais não recebe mais: a entrega vai para alguém da equipe (HandoffMemberSelector).
  def quem_e(id)
    user = equipes.reduce(:&).find { |candidato| candidato.id == id }
    pessoa(user) if user
  end

  def agente_de_ia(id)
    agente = ::Autonomia::Agents::Agent.kept.find_by(account_id: @account.id, id: id)
    { name: agente.name } if agente
  end

  def pessoa(user) = { id: user.id, name: user.available_name }

  # Quem cuida de cada canal no funil em que a conversa cai (ou vai cair).
  def equipes
    @equipes ||= passagens.map { |passagem| passagem.quem_cuida(funis_de(passagem).first&.id) }
  end

  def sem_ninguem = equipes.select(&:empty?)

  def da_conta
    return [] if sem_ninguem.empty?

    @account.users.where(account_users: { integration: false }).to_a
  end

  def em_ordem(users)
    users.uniq.sort_by { |user| ::Crm::OrdemDeNome.chave(user.available_name, user.id) }
  end

  def sem_funil
    @sem_funil ||= passagens.select { |passagem| passagem.vinculos.empty? }
  end

  def funis_de(passagem)
    passagem.vinculos.map(&:pipeline).presence || [::Crm::Entrega::EscolherQuemRecebe.funil_para(passagem.inbox)].compact
  end

  def funis_alvo
    @funis_alvo ||= passagens.flat_map { |passagem| funis_de(passagem) }.uniq
  end

  # A passagem é do funil inteiro: a escolha vale também para os outros canais dele.
  def tambem
    @account.inboxes.where(id: ::Crm::PipelineInbox.where(pipeline_id: funis_alvo.map(&:id), auto_create_card: true).select(:inbox_id))
            .where.not(id: inboxes.map(&:id)).order(:name, :id).pluck(:name)
  end

  # O que falta também precisa ser dele: ligar o canal a um funil, e pôr gente num canal sem ninguém.
  def pode_completar?
    (sem_funil.empty? || pode_ligar_ao_funil?) && (sem_ninguem.empty? || administrador?)
  end

  def pode_ligar_ao_funil?
    policy(::Crm::InboxSetting.new(account: @account)).update? && (funis_alvo.any? || policy(@account.crm_pipelines.new).create?)
  end

  def administrador? = @contexto[:account_user]&.administrator? == true

  def policy(registro) = ::Pundit.policy!(@contexto, registro)
end
