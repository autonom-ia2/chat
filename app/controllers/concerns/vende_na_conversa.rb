# Vender na conversa (#4010), igual no post (SeusPostsCuidadoController) e no anúncio (Crm::MetaAdsCuidadoController). A leitura vem no
# próprio painel, em `sale` (Venda::NaTela), só com a chave da conta.
#
# PUT    …/cuidado/venda  sells_text, entry: { action, name } → o Painel. Começa a vender ou muda o texto. `entry` é quem a tela disse
#        que responderia o Direct: mudou no meio, 422 `attendant_changed`, e nada é feito. Com `status: 'on'`, o mesmo pedido também
#        liga o cuidado, com os campos do PUT …/cuidado: tudo ou nada.
#        Com `later: true`, quando o pedido normal falhou por aqui: 202 { trying: true }, e o servidor tenta sozinho (Venda::ComecarJob), sem
#        ler a Meta agora. Como está fica em `sale.request` (Venda::Pedido), até começar ou ela tocar de novo. Parou no meio, fica só o
#        texto, com `later`.
# POST   …/cuidado/venda/exemplo  sells_text → 202 com poll_url (Venda::ExemploNaFila): "A conversa fica assim", escrita pela IA.
# DELETE …/cuidado/venda  → o Painel. Para de vender; o texto fica guardado e a atendente continua no Direct. Vale também para o post
#        apagado ou antigo e para o anúncio que a Meta não mostra mais: o cuidado é achado aqui, sem depender dela.
#
# Quem inclui tem `painel`, `salvar_o_cuidado!`, `render_o_painel`, `audit_care!` e `load_para_parar` (acha o cuidado sem a Meta), e confere
# a chave de mudar (`ensure_manage`) nas duas. Pôr alguém no Direct pede também `autonomia_manage` (Venda::Comecar).
module VendeNaConversa
  extend ActiveSupport::Concern

  VENDA = Crm::MetaAds::ComentariosIa::Venda

  included do
    before_action :ensure_venda, only: [:vender, :parar_de_vender, :exemplo_da_venda]
    before_action :esquecer_o_pedido, only: [:vender]
    before_action :desistir_do_pedido, only: [:parar_de_vender]
    before_action :load_para_parar, only: [:parar_de_vender]
  end

  def vender
    return tentar_depois if deixar_para_depois?

    ja_vendia = painel.cuidado&.selling_since.present?
    ligar = proc { salvar_o_cuidado! } if ligando?
    VENDA::Comecar.new(painel: painel, account_user: Current.account_user).call(sells_text: o_que_vende, mostrado: mostrado, &ligar)
    pedido_na_fila.encerrar!
    audit_care!(ja_vendia ? 'sale_change' : 'sale_start')
    render_o_painel
  end

  def exemplo_da_venda
    texto = o_que_vende.first(Crm::MetaAdsCommentCare::SELLS_TEXT_LIMIT)
    defer_interactive_ai(VENDA::ExemploNaFila::OPERACAO, { kind: alvo['kind'], inbox_id: painel.caixa_do_direct&.id, sells_text: texto })
  end

  def parar_de_vender
    VENDA::Comecar.parar!(painel, desistindo: @havia_pedido)
    audit_care!('sale_stop')
    render_o_painel
  end

  private

  def parando_de_vender? = action_name == 'parar_de_vender'
  def deixar_para_depois? = action_name == 'vender' && ActiveModel::Type::Boolean.new.cast(params[:later])

  def pedido_na_fila = VENDA::Pedido.new(Current.account, alvo)

  # Ela tocou de novo ou parou: o que o servidor tentava não vale mais, dê certo este ou não. O que ela escreveu fica guardado
  # até a venda começar com ele.
  def esquecer_o_pedido
    pedido_na_fila.deixar_para_depois!(texto: o_que_vende)
  end

  def desistir_do_pedido
    @havia_pedido = pedido_na_fila.deixar_para_depois!
  end

  # O pedido também começa a responder os comentários.
  def ligando?
    raise Crm::MetaAds::ComentariosIa::Painel::Error, 'invalid_status' if params.key?(:status) && params[:status] != 'on'

    params.key?(:status)
  end

  def tentar_depois
    antes = VENDA::Comecar.impressao(Crm::MetaAds::ComentariosIa::Painel.cuidado_do(Current.account.id, alvo))
    cuidado = ligando? ? campos_do_cuidado : nil
    pedido = { id: pedido_na_fila.abrir!(texto: o_que_vende, inbox_id: alvo['inbox_id']), sells_text: o_que_vende, entry: mostrado, antes: antes,
               auditoria: self.class::AUDIT_ACTION }
    VENDA::ComecarJob.perform_later(Current.account_user.id, alvo.slice('kind', 'perfil', 'post_id', 'ad_id'), pedido, cuidado)
    render json: { trying: true }, status: :accepted
  end

  # A chave desligada não impede parar: quem vendia não fica sem como parar.
  def ensure_venda
    head :not_found unless parando_de_vender? || Current.account.feature_enabled?(VENDA::FLAG)
  end

  def com_a_venda(payload, pode_mudar:)
    sale = VENDA::NaTela.new(painel: painel, account_user: Current.account_user, pode_mudar: pode_mudar).payload
    return payload unless sale

    payload.merge(sale: sale.merge(request: (o_pedido if pode_mudar)))
  end

  # { status: 'trying' | 'failed' | 'later', error:, sells_text: }, só para quem pode mudar.
  def o_pedido
    pedido_na_fila.atual&.slice('status', 'error', 'sells_text')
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
