# #3912 PR 3 — a cobrança da Prospecção na página dela: a faixa dos dias grátis e da pausa, e a janela de aceitar e de
# parar. As mesmas respostas do Agente de Cotação (`Insurance::PlanoController`), sem agente: a cobrança é da conta
# (`Cobranca.da_prospeccao`). A porta é a da Prospecção (`prospecting_view` / `prospecting_manage`): quem só usa a
# Prospecção também vê a faixa, com o nome de quem administra.
#
#   GET  .../prospecting/plano            -> o plano para a faixa (`Cobranca#estado`). Sem plano (a Prospecção liberada
#                                            pela marca, de antes da oferta): payload nil.
#   POST .../prospecting/plano/aceitar    { versao } -> o mesmo do GET, depois de gravar
#   POST .../prospecting/plano/parar      { versao } -> idem
#   GET  .../prospecting/plano/historico  -> { historico: [...] }
# Aceitar, parar e o histórico: só o administrador da conta (403 somente_administrador). Sem plano: 404.
class Api::V1::Accounts::Autonomia::Prospecting::PlanoController < Api::V1::Accounts::Autonomia::Prospecting::BaseController
  include ::Autonomia::RespostasDoPlano

  before_action :somente_administrador, only: %i[aceitar parar historico]
  before_action :exigir_plano, only: %i[aceitar parar historico]

  def show
    return render(json: { payload: nil }) if plano.nil?

    render json: { payload: cobranca.estado(administrador: administrador?) }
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
    @plano ||= ::Autonomia::Prospecting::Config.plano(Current.account)
  end

  def exigir_plano
    raise ActiveRecord::RecordNotFound if plano.nil?
  end

  def cobranca
    ::Autonomia::PlanosDeAgente::Cobranca.da_prospeccao(Current.account, user: Current.user)
  end
end
