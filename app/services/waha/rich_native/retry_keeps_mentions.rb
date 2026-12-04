# Prepend em Api::V1::Accounts::Conversations::MessagesController (#3329). O reenvio do Chatwoot regrava
# `content_attributes`. Aqui a mensagem de grupo com pessoa marcada mantém a marcação, somada ao que o reenvio da caixa WAHA
# já mantém (Waha::Conexoes::Reenvio).
module Waha::RichNative::RetryKeepsMentions
  private

  def retry_content_attributes
    attributes = super
    mentions = Waha::MarcacaoNoGrupo.na_mensagem(message)
    return attributes if mentions.empty? || !Waha::MarcacaoNoGrupo.vale?(@conversation)

    attributes.merge(Waha::MarcacaoNoGrupo::CHAVE => mentions)
  end
end
