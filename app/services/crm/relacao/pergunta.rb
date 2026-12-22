# "É uma pessoa próxima de você?" (#4009): a conta pergunta uma vez, e só quando há motivo. Em aberto quando:
# - ninguém respondeu ainda (`relacao_marcada_em` vazia: "Não" também é resposta e grava a data);
# - a conta segue a pessoa. Não saber não conta: sem a leitura da Meta, a pergunta não aparece;
# - alguém da equipe já escreveu a ela, pelo painel ou pelo aplicativo do Instagram.
# A dedução nunca marca ninguém: quem marca é uma pessoa.
class Crm::Relacao::Pergunta
  # As mensagens recentes de saída bastam para saber se a equipe já falou com a pessoa.
  MENSAGENS = 50

  def initialize(contact)
    @contact = contact
  end

  def em_aberto?
    return false if @contact.nil? || !Crm::Relacao.proxima_ligada?(@contact.account)

    sem_resposta? && Contacts::Ficha.de(@contact).conta_segue == true && equipe_ja_falou?
  end

  # A pergunta só faz sentido onde a IA atende: um agente ligado na caixa da pessoa, ou a IA nos comentários.
  def ia_atende?
    caixas_com_agente.any? || ia_nos_comentarios?
  end

  # As caixas do contato em que um agente responde ao cliente hoje, pelo mesmo contrato do atendimento (Agents::Operate): IA
  # ligada na conta, agente atendendo, sem estar parado pela cobrança nem em piloto só para outros telefones. A IA dos
  # comentários não entra: ela não responde no Direct.
  def caixas_com_agente
    return [] unless ::Autonomia::Agents::Config.enabled?(@contact.account)

    @caixas_com_agente ||=
      ::Autonomia::Agents::AgentInbox.kept.porta.includes(:agent)
                                     .where(account_id: @contact.account_id, inbox_id: @contact.contact_inboxes.select(:inbox_id))
                                     .filter_map { |vinculo| vinculo.inbox_id if responde?(vinculo.agent) }
  end

  private

  def responde?(agente)
    operar = ::Autonomia::Agents::Operate
    agente.atende_cliente? && operar.parado_desde(agente).nil? && operar.test_allowlist_permits?(conversas.last, agente)
  end

  def conversas
    Conversation.where(account_id: @contact.account_id, contact_id: @contact.id)
  end

  def sem_resposta?
    @contact.relacao_interessado? && @contact.relacao_marcada_em.nil?
  end

  # Robô, automação e campanha não são a equipe (Operate::PessoaDaEquipe). A mensagem que falhou não chegou à pessoa.
  def equipe_ja_falou?
    pessoa = ::Autonomia::Agents::Operate::PessoaDaEquipe
    Message.where(account_id: @contact.account_id, conversation_id: conversas.select(:id), sender_type: ['User', nil])
           .outgoing.where(private: false).reorder(id: :desc).limit(MENSAGENS)
           .any? { |message| !message.failed? && (pessoa.da_pessoa?(message) || pessoa.eco_do_celular?(message)) }
  end

  def ia_nos_comentarios?
    @contact.account.feature_enabled?(Crm::MetaAds::ComentariosIa::Cuidar::FLAG) &&
      Crm::MetaAdsCommentCare.on.exists?(account_id: @contact.account_id)
  end
end
