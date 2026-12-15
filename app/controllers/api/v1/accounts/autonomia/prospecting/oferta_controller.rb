# #3912 PR 2 — a oferta da Prospecção (decisões 1 e 5), no desenho da oferta da Cotação (`Insurance::OfertaController`).
#
#   GET  .../prospecting/oferta         -> { payload: { dias_gratis, preco_mensal_centavos, moeda } }, o preço da instalação
#   POST .../prospecting/oferta/comecar { dias_gratis, preco_mensal_centavos } -> { payload: { pagina: true } }
# "Quero testar grátis" grava o plano da conta com o preço e os dias de agora (origem `oferta`). A Prospecção não tem
# agente para criar: os dias grátis contam de agora. O pedido leva o preço e os dias que a tela mostrou: se o super admin
# mudou um deles com a página aberta, nada é gravado (409 `oferta_mudou`, com o preço de agora para a tela mostrar).
# Só o administrador da conta (403 somente_administrador, também para quem nem usa a Prospecção): começar é plano com a
# Hub2You, que não vira chave de função. Sem a oferta para esta conta: 404. Tocar de novo (a conta já tem o plano):
# responde como a primeira vez; o GET, aí, é 404, e a tela relê a conta e abre a Prospecção.
#
# Fica fora do `Prospecting::BaseController`: ele exige a Prospecção aberta, e quem vê a oferta ainda não a tem.
class Api::V1::Accounts::Autonomia::Prospecting::OfertaController < Api::V1::Accounts::BaseController
  include ::Autonomia::RespostasDoPlano

  AGENTE = ::Autonomia::PlanoDeAgente::PROSPECCAO

  before_action :exigir_oferta
  before_action :somente_administrador

  def show
    render json: { payload: condicoes }
  end

  # Tocar de novo não mexe no plano: o começo dos dias grátis fica onde estava.
  def comecar
    unless prospeccao.plano(Current.account)
      return render(json: { error: 'oferta_mudou', message: mensagem_do_plano('oferta_mudou'), payload: condicoes }, status: :conflict) if mudou?

      ::Autonomia::PlanosDeAgente.comecar!(account: Current.account, agente: AGENTE, origem: 'oferta', gratis_desde: Time.current)
    end
    render json: { payload: { pagina: prospeccao.enabled?(Current.account) } }
  end

  private

  # Não pode se chamar `config`: é o nome que o Rails usa dentro de todo controller, e o `render` quebraria.
  def prospeccao = ::Autonomia::Prospecting::Config

  def preco = @preco ||= ::Autonomia::PrecosDosAgentes.de(AGENTE)

  def condicoes
    { dias_gratis: preco.dias_gratis, preco_mensal_centavos: preco.preco_mensal_centavos, moeda: preco.moeda }
  end

  def mudou?
    params[:dias_gratis].to_s != preco.dias_gratis.to_s || params[:preco_mensal_centavos].to_s != preco.preco_mensal_centavos.to_s
  end

  # Ver a oferta, só com ela. Começar também com o plano já gravado (o segundo toque, a outra aba).
  def exigir_oferta
    return if prospeccao.oferta?(Current.account)
    return if action_name == 'comecar' && prospeccao.plano(Current.account)

    raise ActiveRecord::RecordNotFound
  end
end
