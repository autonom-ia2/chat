# Faz tocar no painel a ligação que chegou na caixa WAHA (#3502). Mesma regra do Whatsapp::IncomingCallService: quem
# cuida da conversa; sem ninguém, os atendentes online da caixa; sem ninguém online, os da caixa e os administradores.
# Quem o funil esconde não recebe (Crm::Access::Recipients, #1148).
#
# A dona da conversa (#3601, C6 da #3606): com o painel aberto agora (presença real, OnlineStatusTracker, não o status
# que ela escolheu), a ligação toca só para ela. Fora do painel, toca para ela e para quem a regra de sem dona alcança:
# sem isso a ligação não tocava em tela nenhuma.
class Waha::Ligacoes::Toque
  # O motor desiste do toque em 3 min: o que toca há mais tempo que isso já não é toque.
  VALE = 3.minutes

  # A ligação que está tocando agora para esta pessoa, ou nil: quem abre ou recarrega a página no meio do toque (#3530).
  # `pode_ver` é a regra de quem vê a conversa (a policy), conferida no controller.
  def self.tocando_para(account, user, pode_ver:)
    account.calls.waha.incoming.where(status: 'ringing', created_at: VALE.ago..).includes(:conversation, inbox: :channel).order(id: :desc)
           .find { |call| Waha::Ligacoes::Caixa.ligada?(call.inbox) && new(call).para?(user) && pode_ver.call(call.conversation) }
  end

  def initialize(call)
    @call = call
  end

  def tocar
    payload = { event: 'voice_call.incoming', data: Waha::Ligacoes::Dados.de(@call) }
    canais.each { |canal| ActionCable.server.broadcast(canal, payload) }
  end

  # Esta ligação toca para esta pessoa (quem abre a página com ela já tocando, #3530)?
  def para?(user)
    user.pubsub_token.present? && canais.include?(user.pubsub_token)
  end

  private

  def canais
    @canais ||= begin
      dona = @call.conversation.assignee
      if dona&.pubsub_token && no_painel?(dona)
        [dona.pubsub_token]
      else
        # A dona que deixou o status "online" (sem ficar offline sozinha) continua entre os disponíveis da caixa: ela
        # não conta, senão a lista não fica vazia, a reserva não entra e a ligação toca só no painel fechado dela.
        [dona&.pubsub_token, *((online - [dona&.pubsub_token]).presence || reserva)].compact.uniq
      end
    end
  end

  def no_painel?(user)
    OnlineStatusTracker.get_presence(@call.account_id, 'User', user.id).present?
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
