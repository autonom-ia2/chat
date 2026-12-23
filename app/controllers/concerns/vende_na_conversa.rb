# Vender na conversa (#4010), igual no post (SeusPostsCuidadoController) e no anúncio (Crm::MetaAdsCuidadoController). A leitura vem no
# próprio painel, em `sale` (Venda::NaTela), só com a chave da conta.
#
# PUT    …/cuidado/venda  sells_text, entry: { action, name } → o Painel. Começa a vender ou muda o texto. `entry` é quem a tela disse
#        que responderia o Direct: mudou no meio, 422 `attendant_changed`, e nada é feito. Com `status: 'on'`, o mesmo pedido também
#        liga o cuidado, com os campos do PUT …/cuidado: tudo ou nada.
# DELETE …/cuidado/venda  → o Painel. Para de vender; o texto fica guardado e a atendente continua no Direct. Vale também para o post
#        apagado ou antigo e para o anúncio que a Meta não mostra mais: o cuidado é achado aqui, sem depender dela.
#
# Quem inclui tem `painel`, `salvar_o_cuidado!`, `render_o_painel`, `audit_care!` e `load_para_parar` (acha o cuidado sem a Meta), e confere
# a chave de mudar (`ensure_manage`) nas duas. Pôr alguém no Direct pede também `autonomia_manage` (Venda::Comecar).
module VendeNaConversa
  extend ActiveSupport::Concern

  VENDA = Crm::MetaAds::ComentariosIa::Venda

  included do
    before_action :ensure_venda, only: [:vender, :parar_de_vender]
    before_action :load_para_parar, only: [:parar_de_vender]
  end

  def vender
    ja_vendia = painel.cuidado&.selling_since.present?
    ligar = proc { salvar_o_cuidado! } if params.key?(:status)
    raise Crm::MetaAds::ComentariosIa::Painel::Error, 'invalid_status' if ligar && params[:status] != 'on'

    VENDA::Comecar.new(painel: painel, account_user: Current.account_user).call(sells_text: o_que_vende, mostrado: mostrado, &ligar)
    audit_care!(ja_vendia ? 'sale_change' : 'sale_start')
    render_o_painel
  end

  def parar_de_vender
    VENDA::Comecar.parar!(painel)
    audit_care!('sale_stop')
    render_o_painel
  end

  private

  def parando_de_vender? = action_name == 'parar_de_vender'

  # A chave desligada não impede parar: quem vendia não fica sem como parar.
  def ensure_venda
    head :not_found unless parando_de_vender? || Current.account.feature_enabled?(VENDA::FLAG)
  end

  def com_a_venda(payload, pode_mudar:)
    sale = VENDA::NaTela.new(painel: painel, account_user: Current.account_user, pode_mudar: pode_mudar).payload
    sale ? payload.merge(sale: sale) : payload
  end

  def venda_params
    @venda_params ||= params.permit(:sells_text, entry: [:action, :name])
  end

  def o_que_vende
    raise Crm::MetaAds::ComentariosIa::Painel::Error, 'invalid_sells_text' unless venda_params[:sells_text].is_a?(String)

    venda_params[:sells_text]
  end

  def mostrado
    entry = venda_params[:entry].to_h
    { acao: entry['action'], nome: entry['name'] }
  end
end
