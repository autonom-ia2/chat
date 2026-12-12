# #3719 PR 3c — a cobrança do Agente de Cotação na página Cotação: a faixa dos dias grátis, a pausa e a suspensão, e a
# janela de aceitar e de parar. As mesmas respostas da página do contratado (`Agents::PlanoController`), com a porta da
# Cotação (`insurance_view` / `insurance_manage`) em vez da dos Agentes: quem só tem a Cotação também vê a faixa.
#
#   GET  .../insurance/plano            -> o plano para a faixa (`Cobranca#estado`), mais `agente_criado` e `bloqueada`.
#                                          Sem plano (a Cotação de antes da oferta, liberada pela marca): payload nil.
#                                          Com plano e sem agente: os dias ainda não contam, e não há janela.
#   POST .../insurance/plano/aceitar    { versao } -> o mesmo do GET, depois de gravar
#   POST .../insurance/plano/parar      { versao } -> idem
#   GET  .../insurance/plano/historico  -> { historico: [...] }
# Aceitar, parar e o histórico: só o administrador da conta (403 somente_administrador). Sem plano ou sem agente: 404.
class Api::V1::Accounts::Autonomia::Insurance::PlanoController < Api::V1::Accounts::Autonomia::Insurance::BaseController
  include ::Autonomia::RespostasDoPlano

  AGENTE = ::Autonomia::PlanoDeAgente::AGENTE_DE_COTACAO

  before_action :somente_administrador, only: %i[aceitar parar historico]
  before_action :exigir_cobranca, only: %i[aceitar parar historico]

  def show
    return render(json: { payload: nil }) if plano.nil?

    estado = agente ? cobranca.estado(administrador: administrador?) : sem_agente
    render json: { payload: estado.merge('agente_criado' => agente.present?,
                                         'bloqueada' => ::Autonomia::Insurance::Config.bloqueada?(Current.account)) }
  end

  def aceitar
    aceitar_ou_parar { cobranca.aceitar(versao: params[:versao].to_s) }
  end

  def parar
    aceitar_ou_parar { cobranca.parar(versao: params[:versao].to_s) }
  end

  def historico
    render json: { historico: cobranca.historico }
  end

  private

  def plano
    @plano ||= ::Autonomia::PlanoDeAgente.de(Current.account, AGENTE)
  end

  # O Agente de Cotação da conta (o mais novo, não apagado): é ele que a janela nomeia.
  def agente
    return @agente if defined?(@agente)

    @agente = ::Autonomia::PlanosDeAgente::NaConta.agente_do_modelo(Current.account, AGENTE)
  end

  def exigir_cobranca
    raise ActiveRecord::RecordNotFound if plano.nil? || agente.nil?
  end

  def cobranca
    ::Autonomia::PlanosDeAgente::Cobranca.new(agent: agente, user: Current.user)
  end

  # Antes de criar o agente: o plano, sem janela (os dias grátis só contam a partir do agente, decisão 3).
  def sem_agente
    ::Autonomia::Agents::Contratados::Gratis.para_tela(Current.account, AGENTE).merge(
      'pode_mudar' => administrador?, 'janelas' => {},
      'quem_resolve' => Current.account.administrators.where(account_users: { integration: false }).order(:name).pluck(:name)
    )
  end
end
