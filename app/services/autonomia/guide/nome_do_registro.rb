# O nome de um registro da conta no cartão do Guia, só quando a pessoa o vê na plataforma (#4085): o card e a reunião dele, o
# funil, a etapa e a caixa que ela não alcança ficam sem nome. O resto, toda pessoa da conta vê.
class Autonomia::Guide::NomeDoRegistro
  # `nome` é o da automação do motor novo (#2889).
  ATRIBUTOS = %i[name title nome].freeze

  def initialize(account, account_user)
    @account = account
    @account_user = account_user
  end

  # -> o nome, ou nil.
  def de(modelo, id)
    registro = visiveis(modelo).find_by(id: id, account_id: @account.id)
    ATRIBUTOS.filter_map { |atributo| registro.try(atributo).presence }.first if registro
  end

  private

  def visiveis(modelo)
    case modelo.name
    when 'Crm::Card', 'Crm::Pipeline' then do_funil(modelo)
    when 'Crm::PipelineStage' then modelo.where(pipeline_id: do_funil(::Crm::Pipeline).select(:id))
    when 'Crm::Meeting' then modelo.where(card_id: do_funil(::Crm::Card).select(:id))
    when 'Inbox' then caixas
    else modelo
    end
  end

  def do_funil(modelo)
    return modelo.none if @account_user.nil?

    ::Pundit.policy_scope!({ user: @account_user.user, account: @account, account_user: @account_user }, modelo)
  end

  # A mesma regra de `User#assigned_inboxes`, que depende de `Current.account`: o Guia também roda em job.
  def caixas
    return ::Inbox.none if @account_user.nil?
    return ::Inbox.all if @account_user.administrator?

    ::Inbox.where(id: ::InboxMember.where(user_id: @account_user.user_id).select(:inbox_id))
  end
end
