# Vender na conversa (#4010): a faixa no alto de Seus posts. Quem espera uma pessoa da equipe no Direct, de qualquer post e período, e a caixa
# que vende e ficou sem ninguém respondendo. Cada pessoa vê só as conversas e as caixas que já veria. Só com a chave da conta.
#
# GET  vendas_no_direct               → { waiting: [...], stopped: [{ inbox_id, entry: { action, name }, can_bring_back }],
#      not_started: [{ kind, target_id, perfil, error, sells_text }] }. `waiting`: quem quer comprar, quem perguntou um preço e quem ficou sem
#      resposta (Venda::Esperando). `entry`: quem volta (Venda::ComoEntra). `not_started`: o servidor tentou começar a vender e não deu
#      (Venda::Pedido), só para quem pode mudar o cuidado. `sells_text`, só no post: o começo do que ela escreveu, para o
#      reconhecer.
# PUT  vendas_no_direct/:id/chamada   called → o mesmo. `id` é o `sale_id` da pessoa. `true`: alguém a chamou no WhatsApp, e ela sai daqui.
#      `false`: "Ainda não falei", e ela volta. Pede poder escrever na conversa.
# POST vendas_no_direct/volta         inbox_id, entry: { action, name } → { attendant: { id, name } }. Coloca de volta quem respondia, e quem
#      ficou esperando é respondido (Venda::DeVolta). 422 { error }, com os códigos do "Começar a vender".
class Api::V1::Accounts::VendasNoDirectController < Api::V1::Accounts::BaseController
  VENDA = Crm::MetaAds::ComentariosIa::Venda
  AUDIT_ACTION = 'meta_ads_sale_attendant'.freeze
  PROIBIDO = %w[not_inbox_member agent_not_allowed].freeze
  TRECHO = 80

  before_action :ensure_venda

  rescue_from Crm::MetaAds::ComentariosIa::Painel::Error do |error|
    render json: { error: error.code }, status: PROIBIDO.include?(error.code) ? :forbidden : :unprocessable_content
  end

  def index
    render json: faixa
  end

  def chamada
    called = ActiveModel::Type::Boolean.new.cast(params[:called])
    return render json: { error: 'invalid_called' }, status: :unprocessable_content if called.nil?

    sale = Crm::MetaAdsCommentSale.find_by!(id: params[:id], account_id: Current.account.id)
    authorize sale.conversation, :show?
    sale.update!(contacted_at: called ? Time.current : nil)
    render json: faixa
  end

  def volta
    inbox = Current.account.inboxes.find(params[:inbox_id])
    entry = params.permit(entry: [:action, :name])[:entry].to_h
    entrada = VENDA::DeVolta.new(inbox: inbox, account_user: Current.account_user).call(mostrado: { acao: entry['action'], nome: entry['name'] })
    audit!(inbox, entrada)
    render json: { attendant: { id: entrada.agente.id, name: entrada.nome } }
  end

  private

  def ensure_venda
    head :not_found unless Current.account.feature_enabled?(VENDA::FLAG)
  end

  def faixa
    { waiting: VENDA::Esperando.new(account_user: Current.account_user).call, stopped: paradas, not_started: nao_comecaram }
  end

  # O post, só de caixa que a pessoa vê, como na tela dele (SeusPosts::Caixa#ve?). O anúncio não guarda a caixa no pedido: vale a chave de
  # mudar os anúncios, e a tela dele confere o resto. Por isso vai sem o texto.
  def nao_comecaram
    pedidos = VENDA::Pedido.que_nao_deram(Current.account)
    return [] if pedidos.empty?

    caixas = Current.user.assigned_inboxes.where(id: pedidos.pluck('inbox_id').compact).ids
    dela = pedidos.select { |pedido| pedido['kind'] == 'ad' ? muda_anuncio? : muda_post? && caixas.include?(pedido['inbox_id']) }
    dela.map do |pedido|
      trecho = pedido['sells_text'].truncate(TRECHO) if pedido['kind'] == 'post'
      pedido.slice('kind', 'target_id', 'perfil', 'error').merge('sells_text' => trecho)
    end
  end

  def muda_post? = Pundit.policy!(pundit_user, :seus_posts).manage?
  def muda_anuncio? = Pundit.policy!(pundit_user, ::Crm::MetaAdsConnection).update?

  def alcancaveis(ids)
    Autonomia::Agents::CaixaAlcancavel.new(account_user: Current.account_user).filtrar(Current.account.inboxes.where(id: ids))
  end

  def paradas
    vendem = Crm::MetaAdsCommentCare.vendendo.where(account_id: Current.account.id).select(:inbox_id)
    alcancaveis(vendem).order(:id).select { |inbox| VENDA::Ativa.direct_parado?(inbox) }.map do |inbox|
      parada(inbox)
    end
  end

  def parada(inbox)
    entrada = VENDA::ComoEntra.new(inbox).entrada
    { inbox_id: inbox.id, entry: entrada && { action: entrada.acao, name: entrada.nome },
      can_bring_back: entrada.present? && Current.account_user.permission_granted?('autonomia_manage') }
  end

  def audit!(inbox, entrada)
    Audited.audit_class.create!(auditable: Current.account, user: Current.user, action: AUDIT_ACTION,
                                audited_changes: { 'inbox_id' => inbox.id, 'agent_id' => entrada.agente.id, 'action' => 'back' })
  rescue StandardError => e
    ChatwootExceptionTracker.new(e, account: Current.account).capture_exception
  end
end
