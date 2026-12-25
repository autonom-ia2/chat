# As conversas de uma revisão que a dona dela ainda abre, conferidas na hora de mostrar (#3158, B8b): a que ela deixou de ver
# depois da leitura sai do cartão e do que o Guia lê, com o motivo e o link.
module Autonomia::Guide::Revisoes::Visiveis
  module_function

  # -> Set de ids.
  def de(revisao)
    ids = revisao.resultados.pluck('conversa_id')
    return Set.new if ids.empty?

    Conversations::PermissionFilterService.new(revisao.account.conversations, revisao.user, revisao.account, for_reading: true)
                                          .perform.where(id: ids).pluck(:id).to_set
  end
end
