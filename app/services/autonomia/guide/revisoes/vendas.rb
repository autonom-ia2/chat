# As vendas que fecharam no período, para a revisão ler as conversas delas (#4082): "leia as conversas que perdemos este mês e
# me diga por quê". Vale a data em que o card fechou, contando os arquivados depois, como nos números do CRM.
#
# Só os cards que a pessoa vê (`Crm::CardPolicy::Scope`); as conversas passam de novo pela permissão delas (`Selecao`).
class Autonomia::Guide::Revisoes::Vendas
  DESFECHOS = { 'perdida' => 'lost', 'ganha' => 'won' }.freeze

  # `periodo`: do começo do primeiro dia ao fim do último, no fuso da conta.
  def initialize(account:, user:, desfecho:, periodo:)
    @account = account
    @user = user
    @desfecho = DESFECHOS.fetch(desfecho)
    @periodo = periodo
  end

  def total = cards.count

  # A conversa principal do card e as outras ligadas a ele. -> subconsulta de ids.
  def conversas
    ligadas = Crm::CardConversation.where(account_id: @account.id, card_id: cards.select(:id))
    Conversation.where(id: cards.where.not(conversation_id: nil).select(:conversation_id))
                .or(Conversation.where(id: ligadas.select(:conversation_id))).select(:id)
  end

  # Quantas dessas vendas têm alguma destas conversas.
  def com_conversa(ids)
    ligadas = Crm::CardConversation.where(account_id: @account.id, conversation_id: ids).select(:card_id)
    cards.where(conversation_id: ids).or(cards.where(id: ligadas)).count
  end

  # O que a equipe registrou nas vendas desta conversa, para quem lê comparar com o que foi dito.
  def da(conversa)
    ligadas = Crm::CardConversation.where(account_id: @account.id, conversation_id: conversa.id).select(:card_id)
    cards.where(conversation_id: conversa.id).or(cards.where(id: ligadas)).includes(:pipeline, :stage).map do |card|
      { funil: card.pipeline.name, etapa: card.stage.name, fechou_em: card.closed_at.to_date.iso8601,
        motivo_registrado: ::Autonomia::Guide::Revisoes::Mascara.new.call(card.lost_reason).presence }.compact
    end
  end

  private

  def cards
    conta_da_pessoa = @account.account_users.find_by(user_id: @user.id)
    Crm::Cards::VisibleScopeQuery.new(scope: Crm::Card.all, account: @account, user: @user, account_user: conta_da_pessoa).perform
                                 .com_desfecho(@desfecho).where(closed_at: @periodo)
  end
end
