# Faz tocar no painel a ligação que chegou na caixa WAHA (#3502). Mesma regra do Whatsapp::IncomingCallService: quem
# cuida da conversa; sem ninguém, os atendentes online da caixa; sem ninguém online, os da caixa e os administradores.
# Quem o funil esconde não recebe (Crm::Access::Recipients, #1148).
class Waha::Ligacoes::Toque
  def initialize(call)
    @call = call
  end

  def tocar
    payload = { event: 'voice_call.incoming', data: Waha::Ligacoes::Dados.de(@call).merge(direction: @call.direction_label) }
    canais.each { |canal| ActionCable.server.broadcast(canal, payload) }
  end

  private

  def canais
    token = @call.conversation.assignee&.pubsub_token
    return [token] if token

    online.presence || reserva
  end

  def online
    @call.inbox.available_agents.where.not(users: { id: bloqueados }).pluck('users.pubsub_token').compact
  end

  def reserva
    ids = (@call.inbox.member_ids - bloqueados) | @call.account.administrators.ids
    User.where(id: ids).pluck(:pubsub_token).compact
  end

  def bloqueados
    @bloqueados ||= Crm::Access::Recipients.new(@call.conversation).blocked_user_ids
  end
end
