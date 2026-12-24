# Vender na conversa (#4010): "O que Ana vende", na página do agente. O texto mora em cada post ou anúncio (Crm::MetaAdsCommentCare#sells_text);
# aqui só se lê, do que começou por último para o mais antigo.
#
# GET …/agents/:agent_id/vendas → { sales: [{ care_id, kind, target_id, perfil, text, can_change }] }. São os que vendem nas caixas em que este
#     agente responde primeiro, só das que quem olha alcança. Vazio com a chave da conta desligada: a página do agente não muda.
class Api::V1::Accounts::Autonomia::Agents::VendasController < Api::V1::Accounts::Autonomia::BaseController
  VENDA = Crm::MetaAds::ComentariosIa::Venda

  def index
    @agent = agents_scope.find(params[:agent_id])
    render json: { sales: VENDA::Ativa.ligada?(Current.account) ? vendas : [] }
  end

  private

  def vendas
    cares = Crm::MetaAdsCommentCare.vendendo.where(account_id: Current.account.id, inbox_id: caixas.select(:id))
    cares.includes(:inbox).order(selling_since: :desc, id: :desc).map do |care|
      { care_id: care.id, kind: care.target_kind, target_id: care.target_id, perfil: SeusPosts::Perfil.id_do(care.inbox.channel),
        text: care.sells_text, can_change: pode_mudar?(care.target_kind) }
    end
  end

  def caixas
    dele = Current.account.inboxes.where(id: @agent.agent_inboxes.kept.porta.select(:inbox_id))
    ::Autonomia::Agents::CaixaAlcancavel.new(account_user: Current.account_user).filtrar(dele)
  end

  def pode_mudar?(kind)
    @pode_mudar ||= Hash.new do |lido, tipo|
      lido[tipo] = tipo == 'post' ? Pundit.policy!(pundit_user, :seus_posts).manage? : Pundit.policy!(pundit_user, ::Crm::MetaAdsConnection).update?
    end
    @pode_mudar[kind]
  end
end
