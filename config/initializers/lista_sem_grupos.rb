# frozen_string_literal: true

# #3943: "Quem espera" sem grupos, por cima do ConversationFinder do Chatwoot
# (app/finders/conversa_canal/conversation_finder_sem_grupos.rb).
Rails.application.config.to_prepare do
  ConversationFinder.prepend(ConversaCanal::ConversationFinderSemGrupos) unless ConversationFinder <= ConversaCanal::ConversationFinderSemGrupos
end
