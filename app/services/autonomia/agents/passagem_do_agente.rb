# O que a tela do agente diz sobre passar a conversa para uma pessoa (#4229): se isso acontece nos canais em que ele atende,
# quem recebe e quem pode ser escolhido.
#
# `passa` nil: não há o que dizer (não fala com cliente, sem canal, ou sem a IA do CRM, que é quem passa).
# `quem` nil: alguém da equipe. Sem `id`: quem recebe não é uma pessoa da lista (um agente de IA).
# `sem_aviso`: quando só parte dos canais passa, os canais em que ninguém recebe.
class Autonomia::Agents::PassagemDoAgente
  # Nenhum funil tem este id: nenhum acesso por funil o inclui pelo nome.
  FUNIL_QUE_VAI_NASCER = 0

  def initialize(agent:, contexto:)
    @agent = agent
    @account = agent.account
    @contexto = contexto
  end

  def leitura
    return { passa: nil, pode_escolher: false } if passa.nil?

    resposta = { passa: passa, pode_escolher: pode_escolher?, quem: quem, sem_aviso: sem_aviso }
    return resposta unless pode_escolher?

    resposta.merge(equipe: !alguma_vazia?, pessoas: pessoas.map { |user| pessoa(user) }, tambem: tambem)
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
  # canal sem ninguém, qualquer um da conta: a pessoa entra no canal ao salvar. Nunca quem o acesso por funil deixa de
  # fora: a conversa não chegaria a essa pessoa.
  def pessoas
    @pessoas ||= em_ordem(administrador? ? alcancaveis : em_todos)
  end

  # O agente de IA que recebe a conversa, nos canais que já passam. A mesma regra da entrega (Crm::Entrega::ParaIa): parado,
  # fora do canal ou o próprio agente, não recebe, e a conversa vai para alguém da equipe.
  def agente_de_ia
    tipo, id = destino_unico
    return if tipo != 'ai_agent' || id == @agent.id

    passagens.select(&:acontece?).map { |passagem| ::Autonomia::Agents::PassarParaIa.destinos_na_caixa(passagem.inbox) }
             .reduce(:&)&.find { |agente| agente.id == id }
  end

  def inboxes = passagens.map(&:inbox)

  private

  def calcular
    return if @agent.actuation_internal? || @agent.so_comentarios? || passagens.empty?

    so_informa? ? pela_atribuicao : pelo_agente
  end

  def pela_atribuicao
    passagens.all?(&:acontece?) if ia_do_crm?
  end

  # Sem a chave, o próprio agente entrega a conversa à equipe (Operate::Responder#handoff_if_signaled), se houver alguém.
  def pelo_agente
    true unless alguma_vazia?
  end

  def ia_do_crm?
    ::Crm::Config.enabled? && ::Crm::Ai::Config.enabled? && ::Crm::Ai::CredentialResolver.new(account: @account).configured?
  end

  def so_informa? = ::Autonomia::Agents::AgenteSoInforma.ligada?(@account)

  def passagens
    @passagens ||= ::Inbox.where(id: @agent.agent_inboxes.kept.select(:inbox_id), account_id: @account.id).order(:name, :id)
                          .map { |inbox| ::Crm::Entrega::PassagemDaCaixa.new(inbox, agente: @agent) }
  end

  def sem_aviso
    return [] if passa

    faltam = passagens.reject(&:acontece?)
    faltam.size < passagens.size ? faltam.map { |passagem| passagem.inbox.name } : []
  end

  # Um destino só tem nome; com mais de um, é alguém da equipe. Com só parte dos canais passando, é quem já recebe nela: a
  # escolha abre marcada nessa pessoa, e completar o que falta não a troca.
  def quem
    return unless so_informa?

    tipo, id = destino_unico
    return quem_e(id) if tipo == 'user'

    { name: agente_de_ia.name } if agente_de_ia
  end

  def destino_unico
    destinos = regras_que_valem.select { |regra| regra[:enabled] }.map { |regra| [regra[:pool_type], regra[:pool_id]] }.uniq
    destinos.first if destinos.one?
  end

  def regras_que_valem
    valem = passagens.select(&:acontece?).presence || passagens
    valem.flat_map { |passagem| passagem.entradas.map { |entrada| passagem.regra(entrada) } }
  end

  # Quem saiu dos canais não recebe mais: a entrega vai para alguém da equipe (HandoffMemberSelector).
  def quem_e(id)
    user = (passa ? em_todos : pessoas).find { |candidato| candidato.id == id }
    pessoa(user) if user
  end

  def pessoa(user) = { id: user.id, name: user.available_name }

  # Quem cuida de cada canal, em todos os funis em que a conversa dele cai (ou vai cair).
  def equipes
    @equipes ||= passagens.index_with { |passagem| funis_ids(passagem).map { |id| passagem.quem_cuida(id) }.reduce(:&) }
  end

  def em_todos = equipes.values.reduce(:&)

  def alcancaveis
    passagens.reduce((equipes.values.flatten + [@contexto[:user]] + da_conta).uniq) do |lista, passagem|
      funis_ids(passagem).reduce(lista) { |users, id| ::Crm::Entrega::QuemCuida.cuidariam(users, inbox: passagem.inbox, pipeline_id: id) }
    end
  end

  def alguma_vazia?
    passagens.any? { |passagem| funis_ids(passagem).any? { |id| passagem.quem_cuida(id).empty? } }
  end

  # Ainda sem funil: a escolha vai criar um, e recebe quem cuida de todos os funis. Quando o próprio agente entrega (nil), a
  # conversa segue sem card, com quem faz a triagem.
  def funis_ids(passagem) = funis_de(passagem).map(&:id).presence || [(FUNIL_QUE_VAI_NASCER if so_informa?)]

  def da_conta
    return [] unless alguma_vazia?

    @account.users.where(account_users: { integration: false }).to_a
  end

  def em_ordem(users)
    users.uniq.sort_by { |user| ::Crm::OrdemDeNome.chave(user.available_name, user.id) }
  end

  def sem_funil
    @sem_funil ||= passagens.select { |passagem| passagem.entradas.empty? }
  end

  def funis_de(passagem)
    @funis_de ||= {}
    @funis_de[passagem] ||= passagem.entradas.map(&:pipeline).presence ||
                            [::Crm::Entrega::EscolherQuemRecebe.funil_para(passagem.inbox)].compact
  end

  def funis_alvo
    @funis_alvo ||= passagens.flat_map { |passagem| funis_de(passagem) }.uniq
  end

  # A passagem é do funil inteiro: a escolha vale também para os outros canais em que a conversa cai nele.
  def tambem
    @account.inboxes.where(id: ::Crm::PipelineInbox.where(pipeline_id: funis_alvo.map(&:id)).select(:inbox_id))
            .where.not(id: inboxes.map(&:id)).order(:name, :id)
            .select { |inbox| ::Crm::Entrega::PassagemDaCaixa.new(inbox).alcanca?(funis_alvo) }.map(&:name)
  end

  # O que falta também precisa ser dele: ligar o canal a um funil, e pôr gente num canal sem ninguém.
  def pode_completar?
    (sem_funil.empty? || pode_ligar_ao_funil?) && (!alguma_vazia? || administrador?)
  end

  def pode_ligar_ao_funil?
    policy(::Crm::InboxSetting.new(account_id: @account.id)).update? && (sem_funil.all? { |passagem| funis_de(passagem).any? } || pode_criar_funil?)
  end

  # O funil que vai nascer já nasce com a IA e a passagem ligadas.
  def pode_criar_funil?
    novo = policy(::Crm::Pipeline.new(account_id: @account.id))
    novo.create? && novo.manage_ai?
  end

  def administrador? = @contexto[:account_user]&.administrator? == true

  def policy(registro) = ::Pundit.policy!(@contexto, registro)
end
