class SyncDispatcher < BaseDispatcher
  def dispatch(event_name, timestamp, data)
    event_object = Events::Base.new(event_name, timestamp, data)
    publish(event_object.method_name, event_object)
  end

  def listeners
    # Crm::PassagensListener (#1606): precisa de Current.user, que só existe na thread de quem mudou.
    # Carteira::RenovacaoListener (#2898): the outcome of a renewal card is written on its policy before the request
    # that closed the card answers.
    # Crm::MetaAdsCommentReplyListener (#3306): first, so the mark it leaves on the message is there before the inbox bot
    # (AgentBotListener) and every async listener see it.
    # Autonomia::RecusaNaGarantiaListener (#3989): the channel's refusal is on the guarantee question before the panel's retry can
    # clear it from the message, and before the next emission check reads it.
    [Crm::MetaAdsCommentReplyListener.instance, ActionCableListener.instance, AgentBotListener.instance, Crm::PassagensListener.instance,
     Carteira::RenovacaoListener.instance, Autonomia::RecusaNaGarantiaListener.instance]
  end
end

SyncDispatcher.prepend_mod_with('SyncDispatcher')
