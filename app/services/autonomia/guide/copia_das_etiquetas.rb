# A lista de etiquetas que a conversa guarda para o painel (`cached_label_list`), refeita a partir das etiquetas de verdade.
# Sem callback, como `Labels::DestroyService`: é a cópia, não uma mudança na conversa.
module Autonomia::Guide::CopiaDasEtiquetas
  module_function

  def refazer(account, conversas)
    return if conversas.empty?

    account.conversations.where(id: conversas).find_each do |conversa|
      nomes = conversa.labels.pluck(:name).join("#{ActsAsTaggableOn.delimiter} ")
      conversa.update_columns(cached_label_list: nomes) # rubocop:disable Rails/SkipsModelValidations
    end
    ::Conversations::UnreadCounts::FilteredCountInvalidator.new(account).conversation_changed!
  end
end
