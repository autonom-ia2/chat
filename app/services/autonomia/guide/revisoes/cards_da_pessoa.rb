# Os cards do CRM que a pessoa vê (`Crm::CardPolicy`: a chave do CRM na função dela e o alcance) e as conversas deles, para a
# leitura em lote (#4082).
class Autonomia::Guide::Revisoes::CardsDaPessoa
  # O que a Lista do CRM filtra (`Crm::Cards::FilterQuery`). Ela ignora calada o que não conhece, e o grupo viraria o funil inteiro.
  FILTROS = %w[pipeline_id inbox_id owner_id team_id company_id stage_id stage_ids label_ids campaign_source_ids result closed_in entrou_em
               origem anuncio search follow_up_status standalone responsible_kind ai_pending stale_days value_min value_max score_min
               score_max priority external_id action_group waiting mine].freeze

  def initialize(account:, user:)
    @account = account
    @user = user
  end

  def todos
    return Crm::Card.none unless Crm::CardPolicy.new(quem_ve, Crm::Card).index?

    Crm::CardPolicy::Scope.new(quem_ve, Crm::Card.all).resolve
  end

  # Os mesmos da Lista do CRM com estes filtros.
  def da_lista(filtros)
    Crm::Cards::FilterQuery.new(scope: todos, params: filtros.with_indifferent_access, account: @account, account_user: quem_ve[:account_user],
                                conversation_visibility: visibilidade).perform.except(:includes, :preload, :order)
  end

  # Os filtros que a Lista ignora calada para quem não vê aquele dado.
  def fora_do_alcance(filtros)
    fora = []
    fora.push('value_min', 'value_max') unless Crm::ValorDeVenda.ve?(quem_ve[:account_user])
    fora.push('ai_pending') unless Crm::SugestaoDeEtapa.le?(quem_ve[:account_user])
    fora.push('anuncio', *('campaign_source_ids' if so_de_anuncio?(filtros['campaign_source_ids']))) unless visibilidade.anuncio_visivel?
    fora & filtros.keys
  end

  # A conversa principal do card e as outras ligadas a ele.
  def conversas_de(cards)
    ligadas = Crm::CardConversation.where(account_id: @account.id, card_id: cards.reselect(:id))
    Conversation.where(id: cards.where.not(conversation_id: nil).reselect(:conversation_id))
                .or(Conversation.where(id: ligadas.select(:conversation_id))).select(:id)
  end

  private

  def visibilidade = @visibilidade ||= Crm::Conversations::Visibility.new(**quem_ve)

  # Os de divulgação (WhatsApp, e-mail, SMS) continuam filtrando.
  def so_de_anuncio?(campanhas)
    ids = Array(campanhas).flat_map { |campanha| campanha.split(',') }.map(&:strip)
    (ids - Crm::AnuncioDeOrigem::Ids.de_anuncio(@account, ids)).empty?
  end

  def quem_ve
    @quem_ve ||= { user: @user, account: @account, account_user: @account.account_users.find_by(user_id: @user.id) }
  end
end
