# Para quem passar a ligação (#3512): os colegas da caixa, livres primeiro.
# - Livre: online pelo mesmo rastreador da Atribuição (OnlineStatusTracker), membro da caixa que recebe conversas, e
#   sem ligação em curso nem passagem tocando para ele.
# - Sugerido: quem a Atribuição da caixa escolheria agora entre os livres (rodízio da caixa e, no Enterprise, a
#   capacidade). Só lê a fila do rodízio: mostrar a lista não gasta a vez de ninguém.
# - Ocupados: online, mas em ligação (`em_ligacao`) ou marcados como ocupados. Aparecem apagados, sem botão.
# Quem o funil esconde da conversa não aparece (Crm::Access::Recipients, #1148).
class Waha::Ligacoes::Colegas
  def initialize(call:, agent:)
    @call = call
    @agent = agent
  end

  def lista
    livres = ordenar(membros.select { |user| livre?(user) })
    sugerido = sugerido_entre(livres)
    primeiro, outros = livres.partition { |user| user.id == sugerido }
    {
      livres: (primeiro + outros).map { |user| de(user, sugerido: user.id == sugerido) },
      ocupados: membros.select { |user| ocupado?(user) }.map { |user| de(user).merge(em_ligacao: ids_em_ligacao.include?(user.id)) }
    }
  end

  # Quem a lista mostraria: membro da caixa, fora quem pede e quem o funil esconde da conversa.
  def candidato?(user)
    membros.any? { |membro| membro.id == user.id }
  end

  def livre?(user)
    candidato?(user) && presenca[user.id] == 'online' && recebe_conversas.include?(user.id) && ids_em_ligacao.exclude?(user.id)
  end

  def ids_livres
    membros.select { |user| livre?(user) }.map(&:id)
  end

  private

  def membros
    @membros ||= @call.inbox.members.where.not(id: [@agent&.id, *bloqueados].compact).to_a
  end

  def ocupado?(user)
    return false if livre?(user)

    %w[online busy].include?(presenca[user.id])
  end

  def presenca
    @presenca ||= OnlineStatusTracker.get_available_users(@call.account_id).transform_keys(&:to_i)
  end

  def recebe_conversas
    @recebe_conversas ||= @call.account.account_users.where(accepts_conversations: true).pluck(:user_id)
  end

  # Em ligação pelo painel (qualquer caixa da conta) ou com uma passagem tocando para ele.
  def ids_em_ligacao
    @ids_em_ligacao ||= begin
      em_curso = Call.waha.where(account_id: @call.account_id, status: 'in_progress')
      em_curso.pluck(:accepted_by_agent_id).compact | em_curso.flat_map { |call| Waha::Ligacoes::Passagem.para_quem_toca(call) }
    end
  end

  def bloqueados
    Crm::Access::Recipients.new(@call.conversation).blocked_user_ids
  end

  def ordenar(users)
    users.sort_by { |user| user.available_name.to_s.downcase }
  end

  # O rodízio dá a vez ao último da fila que pode receber (AutoAssignment::InboxRoundRobinService).
  def sugerido_entre(livres)
    capazes = livres.map(&:id) & @call.inbox.member_ids_with_assignment_capacity
    fila = ::Redis::Alfred.lrange(format(::Redis::Alfred::ROUND_ROBIN_AGENTS, inbox_id: @call.inbox_id)).map(&:to_i)
    (fila & capazes).last || capazes.first
  end

  def de(user, sugerido: false)
    { id: user.id, nome: user.available_name, avatar: user.avatar_url, sugerido: sugerido }
  end
end
