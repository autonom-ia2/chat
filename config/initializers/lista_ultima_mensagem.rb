# frozen_string_literal: true

# #3901: filtro "Última mensagem" na lista de conversas, por cima do ConversationFinder do Chatwoot
# (app/finders/conversa_canal/conversation_finder_com_ultima_mensagem.rb).
Rails.application.config.to_prepare do
  unless ConversationFinder <= ConversaCanal::ConversationFinderComUltimaMensagem
    ConversationFinder.prepend(ConversaCanal::ConversationFinderComUltimaMensagem)
  end
end
