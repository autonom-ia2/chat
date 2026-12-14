# Cuidar dos comentários (#3306), "só para quem segue" sem o botão: decide se a mensagem da pessoa é do caminho, na hora em que
# ela é gravada e antes dos outros motores (primeiro do SyncDispatcher). A decisão fica na mensagem (Toque.assumiu?) e não
# depende da ordem dos jobs. Só conversa de comentário, com a flag: as outras não custam nada.
#
# Um erro aqui não pode derrubar a mensagem recebida: vai para o rastreador, e ela segue com o agente da caixa.
class Crm::MetaAdsCommentReplyListener < BaseListener
  def message_created(event)
    message = event.data[:message]
    return unless message.incoming? && message.conversation.additional_attributes.try(:key?, 'meta_ads_comment')
    return unless message.account.feature_enabled?(Crm::MetaAds::ComentariosIa::Cuidar::FLAG)

    Crm::MetaAds::ComentariosIa::Toque.resposta!(message)
  rescue StandardError => e
    ChatwootExceptionTracker.new(e, account: event.data[:message]&.account).capture_exception
  end
end
