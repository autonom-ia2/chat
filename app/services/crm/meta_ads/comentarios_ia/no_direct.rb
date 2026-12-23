# Cuidar dos comentários (#4059): o que a conversa no Direct diz do comentário que está com o dono, para a tela não levar a uma
# conversa em que a Meta recusa a mensagem nem pedir de novo o que a equipe já fez por lá.
#
# - `aberto?`: dá para escrever agora. Só pelas 24 h que a Meta dá depois da última mensagem (ou toque num botão) da pessoa: a janela de
#   7 dias depende de uma aprovação da Meta, e a mensagem voltaria recusada.
# - `atendido?`: alguém da equipe respondeu por lá depois de o comentário ficar com o dono (pelo painel ou pelo aplicativo do Instagram).
#   Quando não se sabe se o privado saiu, basta a equipe ter aberto a conversa depois da tentativa: era só conferir.
class Crm::MetaAds::ComentariosIa::NoDirect
  NAO_SE_SABE = 'private_reply_unsure'.freeze
  EQUIPE = Autonomia::Agents::Operate::PessoaDaEquipe
  JANELA = Conversations::MessageWindowService::MESSAGING_WINDOW_24_HOURS

  # acoes: as da IA nos comentários da lista (Crm::MetaAdsCommentAction). Vale a mais nova com conversa em cada comentário.
  def initialize(acoes)
    com_conversa = acoes.select { |acao| acao.conversation.present? && Crm::MetaAds::ComentariosIa::Esperando::COM_O_DONO.include?(acao.action) }
    @acoes = com_conversa.group_by(&:comment_id).transform_values { |do_comentario| do_comentario.max_by(&:at) }
  end

  def aberto?(comment_id)
    conversa = @acoes[comment_id.to_s]&.conversation
    return false if conversa.nil?

    escreveram.include?(conversa.id) || Crm::MetaAds::ComentariosIa::JanelaDoToque.toque(conversa).to_i > JANELA.ago.to_i
  end

  def atendido?(comment_id)
    acao = @acoes[comment_id.to_s]
    acao.present? && (conferida?(acao) || respondida?(acao))
  end

  private

  def conferida?(acao)
    visto = acao.conversation.agent_last_seen_at
    acao.action == NAO_SE_SABE && visto.present? && visto > acao.at
  end

  def respondida?(acao)
    da_equipe.fetch(acao.conversation_id, []).any? { |mensagem| mensagem.created_at > acao.at }
  end

  # As conversas em que a pessoa escreveu nas últimas 24 h: uma consulta para a lista toda.
  def escreveram
    @escreveram ||= Message.unscope(:order).where(conversation_id: conversas, message_type: :incoming, created_at: JANELA.ago..)
                           .distinct.pluck(:conversation_id).to_set
  end

  def conversas
    @acoes.values.map(&:conversation_id).uniq
  end

  # Uma consulta para todas as conversas da lista, só com o que veio depois de o comentário de cada uma ficar com o dono. O eco do
  # aplicativo vem sem remetente; robô e modelo ficam de fora já no banco.
  def da_equipe
    @da_equipe ||= Message.unscope(:order)
                          .where(conversation_id: conversas, message_type: :outgoing, private: false, sender_type: ['User', nil])
                          .where("EXISTS (SELECT 1 FROM #{Crm::MetaAdsCommentAction.table_name} acao WHERE acao.id IN (:ids) " \
                                 'AND acao.conversation_id = messages.conversation_id AND acao.at < messages.created_at)',
                                 ids: @acoes.values.map(&:id))
                          .select { |mensagem| !mensagem.failed? && (EQUIPE.da_pessoa?(mensagem) || EQUIPE.eco_do_celular?(mensagem)) }
                          .group_by(&:conversation_id)
  end
end
