# Vender na conversa (#4010): quem vai responder o Direct quando a dona tocar em "Começar a vender". A tela diz isto antes do
# toque, e o Comecar usa a mesma leitura: o que ela leu é o que acontece.
#
# - `usa`: já há uma atendente nossa respondendo. Nada muda.
# - `poe`: a atendente nossa que está parada nesse Direct volta. Sem ninguém nele, volta quem respondia por último, ou entra o único agente
#   da conta que serve.
# - `cria`: nenhum serve, ou dois ou mais (o sistema não escolhe por ela): nasce uma atendente nova.
#
# Serve quem já fala com cliente e pode vender: nem só de comentários, nem contratado do catálogo, nem a Lia, nem em piloto, nem
# da equipe deste mesmo Direct. `entrada` é nil quando a venda não cabe, e `recusa` diz por quê.
class Crm::MetaAds::ComentariosIa::Venda::ComoEntra
  PORTA = Crm::MetaAds::ComentariosIa::Porta
  NOMES = %w[Ana Clara Duda Laura Nina].freeze
  # Em quantas conversas, das mais recentes, se procura quem respondia.
  RECENTES = 100

  # agente: nil quando vai nascer.
  Entrada = Struct.new(:acao, :nome, :agente, keyword_init: true) do
    def usa? = acao == 'usa'
    def na_tela = { acao: acao, nome: nome }
  end

  def initialize(inbox)
    @inbox = inbox
    @account = inbox.account
  end

  def entrada
    return @entrada if defined?(@entrada)

    @entrada = recusa ? nil : (da_porta || quem_respondia || unico_que_serve || nova)
  end

  def recusa
    return @recusa if defined?(@recusa)

    @recusa = porta ? ('agent_cannot_sell' unless responde? || pode_voltar?(porta)) : ('outside_bot' if robo_de_fora?)
  end

  private

  def porta
    return @porta if defined?(@porta)

    @porta = Autonomia::Agents::QuemResponde.porta_da_caixa(@inbox)&.agent
  end

  def da_porta
    Entrada.new(acao: responde? ? 'usa' : 'poe', nome: porta.name, agente: porta) if porta
  end

  def responde?
    PORTA.motivo_do(porta).nil?
  end

  # Parada por alguém da conta: ligada de novo, responde. A pausa da cobrança e o agente interno não se resolvem ligando.
  def pode_voltar?(agente)
    !agente.operating? && !agente.actuation_internal? && agente.agent_type != PORTA::LIA && !agente.contratado? &&
      Autonomia::Agents::Operate.test_allowlist_permits?(nil, agente)
  end

  def robo_de_fora?
    AgentBotInbox.joins(:agent_bot).where(inbox_id: @inbox.id).where.not(agent_bots: { outgoing_url: [nil, ''] }).exists?
  end

  # Quem saiu deste Direct também parou, se não atende em outro lugar. A que alguém parou e tem outra caixa continua parada.
  def quem_respondia
    id = Autonomia::Agents::AgentEvent.replied.where(conversation_id: conversas_recentes).order(id: :desc).pick(:autonomia_agent_id)
    agente = id && da_conta.where.not(id: da_equipe).find_by(id: id)
    Entrada.new(acao: 'poe', nome: agente.name, agente: agente) if agente && volta?(agente)
  end

  def volta?(agente)
    return serve?(agente) if agente.operating?

    !agente.draft? && !agente.so_comentarios? && pode_voltar?(agente) && agente.agent_inboxes.kept.none?
  end

  def conversas_recentes
    @inbox.conversations.order(last_activity_at: :desc).limit(RECENTES).ids
  end

  def unico_que_serve
    servem = da_conta.where(status: :active, enabled: true).where.not(id: da_equipe).select { |agente| serve?(agente) }
    Entrada.new(acao: 'poe', nome: servem.first.name, agente: servem.first) if servem.one?
  end

  def serve?(agente)
    !agente.so_comentarios? && !agente.contratado? && PORTA.motivo_do(agente).nil?
  end

  # A equipe (área) deste Direct já tem vínculo com a caixa, e um agente só pode ter um.
  def da_equipe
    Autonomia::Agents::AgentInbox.kept.where(inbox_id: @inbox.id).select(:autonomia_agent_id)
  end

  # O primeiro nome que nenhum agente da conta usa: duas "Ana" se confundem na lista.
  def nova
    usados = da_conta.pluck(:name).map(&:downcase)
    Entrada.new(acao: 'cria', nome: NOMES.find { |nome| usados.exclude?(nome.downcase) } || NOMES.first)
  end

  def da_conta
    Autonomia::Agents::Agent.kept.where(account_id: @account.id)
  end
end
