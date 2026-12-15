# #3912 PR 2 — a oferta da Prospecção (decisões 1 e 5), no desenho da oferta da Cotação (`Insurance::OfertaController`).
#
#   GET  .../prospecting/oferta         -> { payload: { dias_gratis, preco_mensal_centavos, moeda } }, o preço da instalação
#   POST .../prospecting/oferta/comecar -> { payload: { pagina: true } }
# "Quero testar grátis" grava o plano da conta com o preço e os dias de agora (origem `oferta`). A Prospecção não tem
# agente para criar: os dias grátis contam de agora.
# Só o administrador da conta (403 somente_administrador): começar é plano com a Hub2You, que não vira chave de função.
# Sem a oferta para esta conta: 404. Tocar de novo (a conta já tem o plano): responde como a primeira vez.
#
# Fica fora do `Prospecting::BaseController`: ele exige a Prospecção aberta, e quem vê a oferta ainda não a tem.
class Api::V1::Accounts::Autonomia::Prospecting::OfertaController < Api::V1::Accounts::BaseController
  include ::Autonomia::RespostasDoPlano

  AGENTE = ::Autonomia::PlanoDeAgente::PROSPECCAO

  before_action -> { check_module_permission!('prospecting') }
  before_action :exigir_oferta
  before_action :somente_administrador

  def show
    preco = ::Autonomia::PrecosDosAgentes.de(AGENTE)
    render json: { payload: { dias_gratis: preco.dias_gratis, preco_mensal_centavos: preco.preco_mensal_centavos,
                              moeda: preco.moeda } }
  end

  # Tocar de novo não mexe no plano: o começo dos dias grátis fica onde estava.
  def comecar
    unless prospeccao.plano(Current.account)
      ::Autonomia::PlanosDeAgente.comecar!(account: Current.account, agente: AGENTE, origem: 'oferta', gratis_desde: Time.current)
    end
    render json: { payload: { pagina: prospeccao.enabled?(Current.account) } }
  end

  private

  # Não pode se chamar `config`: é o nome que o Rails usa dentro de todo controller, e o `render` quebraria.
  def prospeccao = ::Autonomia::Prospecting::Config

  def exigir_oferta
    raise ActiveRecord::RecordNotFound unless prospeccao.oferta?(Current.account) || prospeccao.plano(Current.account)
  end
end
