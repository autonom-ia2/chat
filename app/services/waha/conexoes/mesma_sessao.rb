# As outras caixas que usam a mesma sessão do WhatsApp (#3326). São duplicadas de antes do #2478: caem e voltam juntas, e
# cada uma tem o seu conector.
module Waha::Conexoes::MesmaSessao
  module_function

  def outras(inbox)
    sessao = inbox.channel.additional_attributes.to_h['session']
    return Inbox.none if sessao.blank?

    Inbox.where(channel: Channel::Api.where("additional_attributes ->> 'provider' = 'waha'")
                                     .where("additional_attributes ->> 'session' = ?", sessao))
         .where.not(id: inbox.id)
  end
end
