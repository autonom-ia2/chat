# As vendas que fecharam no período, para a revisão ler as conversas delas (#4082): "leia as conversas que perdemos este mês e
# me diga por quê". Vale a data em que o card fechou, contando os arquivados depois, como nos números do CRM.
#
# Só os cards que a pessoa vê (`CardsDaPessoa`); as conversas passam de novo pela permissão delas (`Selecao`).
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

  # -> subconsulta de ids.
  def conversas = da_pessoa.conversas_de(cards)

  # Quantas dessas vendas têm alguma destas conversas.
  def com_conversa(ids)
    ligadas = Crm::CardConversation.where(account_id: @account.id, conversation_id: ids).select(:card_id)
    cards.where(conversation_id: ids).or(cards.where(id: ligadas)).count
  end

  # O que a equipe registrou nas vendas desta conversa, para quem lê comparar com o que foi dito.
  def da(conversa)
    ligadas = Crm::CardConversation.where(account_id: @account.id, conversation_id: conversa.id).select(:card_id)
    cards.where(conversation_id: conversa.id).or(cards.where(id: ligadas)).includes(:pipeline, :stage).map do |card|
      { funil: card.pipeline.name, etapa: card.stage.name, fechou_em: dia(card.closed_at),
        motivo_registrado: ::Autonomia::Guide::Revisoes::Mascara.new.call(card.lost_reason).presence }.compact
    end
  end

  private

  def cards = da_pessoa.todos.com_desfecho(@desfecho).where(closed_at: @periodo)

  def da_pessoa = @da_pessoa ||= ::Autonomia::Guide::Revisoes::CardsDaPessoa.new(account: @account, user: @user)

  # O dia no fuso da conta, o mesmo do período. Sem período, vem também a venda antiga que não guardou quando fechou.
  def dia(quando) = quando&.in_time_zone(Filters::DateFilterHelper.fuso_da_conta(@account))&.to_date&.iso8601
end
