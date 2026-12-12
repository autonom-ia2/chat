# #3719 PR 2 — o aceite e a parada da cobrança do agente contratado, na página dele (`Planos::Cobranca`).
#
#   GET  .../agents/:agent_id/plano            -> o plano para a faixa (`Gratis.para_tela`) mais `pode_mudar`,
#                                                 `quem_resolve` (os nomes de quem administra a conta) e `janelas`
#                                                 (`aceitar` e `parar`, as que valem agora: título, subtítulo, itens,
#                                                 botão, a linha do registro e a `versao`; só para quem administra)
#   POST .../agents/:agent_id/plano/aceitar    { versao } -> o mesmo do GET, depois de gravar
#   POST .../agents/:agent_id/plano/parar      { versao } -> idem
#   GET  .../agents/:agent_id/plano/historico  -> { historico: [linhas do registro, da mais nova para a mais antiga] }
#   Recusado: 403 somente_administrador (aceitar, parar e o histórico, que diz quem decidiu e por quanto), 409
#   aviso_mudou (com o estado novo em `payload`, para a janela nova) e 422 liberado | nada_a_parar. Agente de outra
#   conta, de sistema ou sem plano de cobrança (nem contratado, nem o Agente de Cotação, #3719 PR 3a): 404.
#
# Ler pede `autonomia_view` (BaseController). Aceitar e parar a cobrança é só do administrador da conta (decisão 6:
# plano, faturas e pagamentos não viram chave de função, regra do Financeiro no CLAUDE.md).
class Api::V1::Accounts::Autonomia::Agents::PlanoController < Api::V1::Accounts::Autonomia::BaseController
  include ::Autonomia::DadosDoContratado

  before_action :buscar_agente_cobrado
  before_action :somente_administrador, only: %i[aceitar parar historico]

  def show
    render json: { payload: cobranca.estado(administrador: administrador?) }
  end

  def aceitar
    render json: { payload: cobranca.aceitar(versao: params[:versao].to_s) }
  rescue ::Autonomia::PlanosDeAgente::Cobranca::Invalida => e
    recusar(e.codigo)
  end

  def parar
    render json: { payload: cobranca.parar(versao: params[:versao].to_s) }
  rescue ::Autonomia::PlanosDeAgente::Cobranca::Invalida => e
    recusar(e.codigo)
  end

  def historico
    render json: { historico: cobranca.historico }
  end

  private

  # O contratado ou o Agente de Cotação com plano (#3719 PR 3a): quem tem cobrança. A Cotação de antes da oferta não tem
  # plano nem dias contados, e não tem o que mostrar aqui. O resto é 404.
  def buscar_agente_cobrado
    @agent = agents_scope.find(params[:agent_id])
    chave = ::Autonomia::Agents::Contratados::Gratis.chave_do(@agent)
    raise ActiveRecord::RecordNotFound if chave.nil?
    raise ActiveRecord::RecordNotFound if chave == ::Autonomia::PlanoDeAgente::AGENTE_DE_COTACAO &&
                                          ::Autonomia::PlanoDeAgente.de(Current.account, chave).nil?
  end

  def cobranca
    ::Autonomia::PlanosDeAgente::Cobranca.new(agent: @agent, user: Current.user)
  end

  def administrador?
    Current.account_user&.administrator? || false
  end

  def somente_administrador
    return if administrador?

    render json: { error: 'somente_administrador', message: mensagem('somente_administrador') }, status: :forbidden
  end

  # A janela mudou: a resposta leva o estado de agora, e a tela mostra a janela nova sem outro pedido.
  def recusar(codigo)
    corpo = { error: codigo, message: mensagem(codigo) }
    return render(json: corpo.merge(payload: cobranca.estado(administrador: true)), status: :conflict) if codigo == 'aviso_mudou'

    render json: corpo, status: :unprocessable_entity
  end

  def mensagem(codigo)
    I18n.t("autonomia.planos_de_agente.errors.#{codigo}")
  end
end
