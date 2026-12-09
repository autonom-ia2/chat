module Enterprise::SyncDispatcher
  def listeners
    super + [
      Captain::ConversationOutcomeEventListener.instance,
      # #3506: a linha da ligação WAHA dispara o toque do painel que chegou antes dela.
      Waha::Ligacoes::LinhaListener.instance
    ]
  end
end
