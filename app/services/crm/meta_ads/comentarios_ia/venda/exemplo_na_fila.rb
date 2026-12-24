# Vender na conversa (#4010): o Exemplo fora da requisição (Crm::Ai::InteractiveOperation). Ler o texto, abrir o link e escrever passam dos 15 s
# do rack-timeout. O pedido guarda o texto da dona e a caixa, por meia hora, como todo pedido interativo.
module Crm::MetaAds::ComentariosIa::Venda::ExemploNaFila
  OPERACAO = 'comment_sale_example'.freeze

  module_function

  # As guardas da rota, conferidas de novo ao rodar e ao ler o resultado: mudar o cuidado, e poder vender naquela caixa.
  def autorizar!(contexto, inputs)
    do_post = inputs.fetch(:kind) == 'post'
    Pundit.authorize(contexto, do_post ? :seus_posts : ::Crm::MetaAdsConnection, do_post ? :manage? : :update?)
    inbox = contexto[:account].inboxes.find_by(id: inputs.fetch(:inbox_id))
    ativa = Crm::MetaAds::ComentariosIa::Venda::Ativa
    raise Pundit::NotAuthorizedError unless ativa.pode_oferecer_a_venda?(inbox: inbox, account_user: contexto[:account_user])
  end

  def executar(contexto, inputs)
    Crm::MetaAds::ComentariosIa::Venda::Exemplo.new(account: contexto[:account], texto: inputs.fetch(:sells_text)).call
  end
end
