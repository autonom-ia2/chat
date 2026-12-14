# #3719 PR 3c — a oferta do Agente de Cotação (decisões 2, 3 e 6).
#
#   GET  .../insurance/oferta         -> { payload: { dias_gratis, preco_mensal_centavos, moeda } }, o preço da instalação
#   POST .../insurance/oferta/comecar -> { payload: { pagina: true } }
# "Quero testar grátis" grava o plano da conta com o preço e os dias de agora (origem `oferta`). Os dias grátis contam a
# partir de quando a conta criar o agente (decisão 3); se ela já tem um, de agora.
# Só o administrador da conta (403 somente_administrador): começar é plano com a Hub2You, que não vira chave de função.
# Sem a oferta para esta conta: 404. Tocar de novo (a conta já tem o plano): responde como a primeira vez.
#
# Fica fora do `Insurance::BaseController`: ele exige a página aberta, e quem vê a oferta ainda não a tem.
class Api::V1::Accounts::Autonomia::Insurance::OfertaController < Api::V1::Accounts::BaseController
  include ::Autonomia::RespostasDoPlano

  AGENTE = ::Autonomia::PlanoDeAgente::AGENTE_DE_COTACAO

  before_action -> { check_module_permission!('insurance') }
  before_action :exigir_oferta
  before_action :somente_administrador

  def show
    preco = ::Autonomia::PrecosDosAgentes.de(AGENTE)
    render json: { payload: { dias_gratis: preco.dias_gratis, preco_mensal_centavos: preco.preco_mensal_centavos,
                              moeda: preco.moeda } }
  end

  # Tocar de novo não mexe no plano: o começo dos dias grátis fica onde estava.
  def comecar
    unless cotacao.plano(Current.account)
      ja_tem_agente = ::Autonomia::PlanosDeAgente::NaConta.agente_do_modelo(Current.account, AGENTE).present?
      ::Autonomia::PlanosDeAgente.comecar!(account: Current.account, agente: AGENTE, origem: 'oferta',
                                           gratis_desde: (Time.current if ja_tem_agente))
    end
    render json: { payload: { pagina: cotacao.pagina?(Current.account) } }
  end

  private

  # Não pode se chamar `config`: é o nome que o Rails usa dentro de todo controller, e o `render` quebraria.
  def cotacao = ::Autonomia::Insurance::Config

  def exigir_oferta
    raise ActiveRecord::RecordNotFound unless cotacao.oferta?(Current.account) || cotacao.plano(Current.account)
  end
end
