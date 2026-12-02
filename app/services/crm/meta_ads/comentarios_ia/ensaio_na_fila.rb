# Cuidar dos comentários (#3306): o Ensaio fora da requisição (Crm::Ai::InteractiveOperation). São várias idas seguidas à IA,
# e o rack-timeout de produção corta em 15 s. O pedido guarda o alvo, o texto do dono e o texto do arquivo, já lido na
# requisição; o agente é montado de novo aqui, em memória, igual ao que a criação grava.
module Crm::MetaAds::ComentariosIa::EnsaioNaFila
  OPERACAO = 'comment_agent_rehearsal'.freeze

  module_function

  # As guardas da rota, conferidas de novo ao rodar e ao ler o resultado: criar agente, mudar o cuidado e ver as caixas.
  def autorizar!(contexto, inputs)
    conta, pessoa = contexto.values_at(:account, :account_user)
    ligado = Crm::MetaAds::ComentariosIa::Escrita.ligada?(conta) && Autonomia::Agents::Config.enabled?(conta)
    raise Pundit::NotAuthorizedError unless ligado && pessoa.permission_granted?('autonomia_manage')

    do_post = inputs.dig(:alvo, :kind) == 'post'
    Pundit.authorize(contexto, do_post ? :seus_posts : ::Crm::MetaAdsConnection, do_post ? :manage? : :update?)
    raise Pundit::NotAuthorizedError unless ve_as_caixas?(contexto, inputs.fetch(:inbox_ids))
  end

  # Como InboxPolicy#show?, que lê a pessoa de Current: no job ela ainda não está lá.
  def ve_as_caixas?(contexto, ids)
    contexto[:account_user].administrator? || contexto[:user].inboxes.where(account_id: contexto[:account].id, id: ids).count == ids.size
  end

  # O resultado do Ensaio. `assunto_proibido`: o que valeu nele, para a tela mostrar o que o dono já tinha escrito.
  def executar(contexto, inputs)
    fonte = Crm::MetaAds::ComentariosIa::Fonte.do_alvo(contexto[:account], inputs[:alvo])
    return { status: 'post_not_found' } if fonte.nil?

    agente = Crm::MetaAds::ComentariosIa::CriarAgente.montar(account: contexto[:account], user: contexto[:user], texto: inputs[:texto])
    Crm::MetaAds::ComentariosIa::Ensaio.new(fonte: fonte, agente: agente, **inputs.slice(:material, :assunto_proibido, :perguntas)).call
                                       .merge(inputs.slice(:assunto_proibido, :arquivo_lido))
  end
end
