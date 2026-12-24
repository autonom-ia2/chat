# Cuidar dos comentários (#4059): o que a conversa no Direct diz do comentário que está com o dono, para a tela não levar a uma
# conversa em que a Meta recusa a mensagem nem pedir de novo o que a equipe já fez por lá.
#
# - `aberto?`: dá para escrever agora. Só pelas 24 h que a Meta dá depois da última mensagem (ou toque num botão) da pessoa: a janela de
#   7 dias depende de uma aprovação da Meta, e a mensagem voltaria recusada.
# - `atendido?`: alguém da equipe respondeu por lá depois de o comentário ficar com o dono (pelo painel ou pelo aplicativo do Instagram).
#   Quando não se sabe se o privado saiu, basta a equipe ter aberto a conversa depois da tentativa: era só conferir.
class Crm::MetaAds::ComentariosIa::NoDirect
  # O que diz se a mensagem é de uma pessoa da equipe, sem trazer o texto.
  SO_A_AUTORIA = %i[id conversation_id created_at message_type sender_type private status content_attributes additional_attributes].freeze
  NAO_SE_SABE = 'private_reply_unsure'.freeze
  EQUIPE = Autonomia::Agents::Operate::PessoaDaEquipe
  JANELA = Conversations::MessageWindowService::MESSAGING_WINDOW_24_HOURS

  # A equipe abriu a conversa para conferir se o privado saiu, e a visita ainda não está gravada: o painel de conversas grava uma por hora.
  def self.falta_conferir?(conversation)
    return false unless conversation.additional_attributes.to_h.key?('meta_ads_comment')

    Crm::MetaAdsCommentAction.where(conversation_id: conversation.id, action: NAO_SE_SABE)
                             .exists?(at: (conversation.agent_last_seen_at || Time.zone.at(0))..)
  end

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
    respondeu_em = da_equipe[acao.conversation_id]
    respondeu_em.present? && respondeu_em > acao.at
  end

  # As conversas em que a pessoa escreveu nas últimas 24 h: uma consulta para a lista toda.
  def escreveram
    @escreveram ||= Message.unscope(:order).where(conversation_id: conversas, message_type: :incoming, created_at: JANELA.ago..)
                           .distinct.pluck(:conversation_id).to_set
  end

  def conversas
    @acoes.values.map(&:conversation_id).uniq
  end

  # { conversa => a hora da última resposta da equipe }, só com o que veio depois de o comentário de cada uma ficar com o dono. Lida em lotes
  # e sem o texto: a conversa pode ser longa. O eco do aplicativo vem sem remetente; robô e modelo ficam de fora já no banco.
  def da_equipe
    @da_equipe ||= respostas.find_each.with_object({}) do |mensagem, ultima|
      next if mensagem.failed? || !(EQUIPE.da_pessoa?(mensagem) || EQUIPE.eco_do_celular?(mensagem))

      ultima[mensagem.conversation_id] = [ultima[mensagem.conversation_id], mensagem.created_at].compact.max
    end
  end

  def respostas
    Message.unscope(:order).select(SO_A_AUTORIA)
           .where(conversation_id: conversas, message_type: :outgoing, private: false, sender_type: ['User', nil])
           .where(ficou_antes_da_mensagem.arel.exists)
  end

  # O comentário da mesma conversa que ficou com o dono antes da mensagem.
  def ficou_antes_da_mensagem
    acao = Crm::MetaAdsCommentAction.arel_table
    mensagem = Message.arel_table
    Crm::MetaAdsCommentAction.unscoped.where(id: @acoes.values.map(&:id))
                             .where(acao[:conversation_id].eq(mensagem[:conversation_id])).where(acao[:at].lt(mensagem[:created_at]))
  end
end
