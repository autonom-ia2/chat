# As conversas de uma revisão que a dona dela ainda abre, conferidas na hora de mostrar (#3158, B8b): a que ela deixou de ver
# depois da leitura sai do cartão e do que o Guia lê, com o motivo e o link. Cada uma vem com o nome do cliente: é por ele, e não pelo
# número, que a pessoa sabe de qual conversa se trata.
module Autonomia::Guide::Revisoes::Visiveis
  module_function

  # -> { id da conversa => nome do cliente }. Sem nome, o telefone ou o e-mail; nil quando não há nenhum.
  def de(revisao)
    ids = revisao.resultados.pluck('conversa_id')
    return {} if ids.empty?

    vistas = Conversations::PermissionFilterService.new(revisao.account.conversations, revisao.user, revisao.account, for_reading: true)
                                                   .perform.where(id: ids).pluck(:id)
    Conversation.where(id: vistas).left_joins(:contact)
                .pluck('conversations.id', 'contacts.name', 'contacts.phone_number', 'contacts.email')
                .to_h { |id, *como| [id, como.compact_blank.first&.squish] }
  end
end
