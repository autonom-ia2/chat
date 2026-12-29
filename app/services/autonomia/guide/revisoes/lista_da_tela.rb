# A lista de conversas da tela, com os mesmos filtros e a mesma permissão, inteira e não uma página (#4082).
class Autonomia::Guide::Revisoes::ListaDaTela < ConversationFinder
  def escopo
    set_up
    filter_by_assignee_type
    return @conversations if params[:updated_within].blank?

    @conversations.where('conversations.updated_at > ?', Time.zone.now - params[:updated_within].to_i.seconds)
  end

  private

  # A busca por texto (`q`) parte daqui: na tela, de uma página.
  attr_reader :conversations
end
