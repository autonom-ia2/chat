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
    # Autonomia::RecusaNaGarantiaListener (#3989): before ActionCableListener, so the channel's refusal is on the guarantee question
    # before the panel shows the failed message and its retry can clear it, and before the next emission check reads it.
    # Carteira::LinkDosSegurosListener (#4145): also before the inbox bot, for the same reason.
    [Crm::MetaAdsCommentReplyListener.instance, Carteira::LinkDosSegurosListener.instance, Autonomia::RecusaNaGarantiaListener.instance,
     ActionCableListener.instance, AgentBotListener.instance, Crm::PassagensListener.instance, Carteira::RenovacaoListener.instance]
  end
end

SyncDispatcher.prepend_mod_with('SyncDispatcher')
