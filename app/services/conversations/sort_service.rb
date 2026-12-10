class Conversations::SortService
  DEFAULT_SORT = 'last_activity_at_desc'.freeze
  SORT_OPTIONS = {
    'last_activity_at_asc' => %w[sort_on_last_activity_at asc],
    'last_activity_at_desc' => %w[sort_on_last_activity_at desc],
    'last_message_at_asc' => %w[sort_on_last_message_at asc],
    'last_message_at_desc' => %w[sort_on_last_message_at desc],
    'created_at_asc' => %w[sort_on_created_at asc],
    'created_at_desc' => %w[sort_on_created_at desc],
    'priority_asc' => %w[sort_on_priority asc],
    'priority_desc' => %w[sort_on_priority desc],
    'waiting_since_asc' => %w[sort_on_waiting_since asc],
    'waiting_since_desc' => %w[sort_on_waiting_since desc],
    'priority_desc_created_at_asc' => %w[sort_on_priority_created_at desc],
    'unread' => %w[sort_on_unread desc],

    # To be removed in v3.5.0
    'latest' => %w[sort_on_last_activity_at desc],
    'sort_on_created_at' => %w[sort_on_created_at asc],
    'sort_on_priority' => %w[sort_on_priority desc],
    'sort_on_waiting_since' => %w[sort_on_waiting_since asc]
  }.with_indifferent_access.freeze

  # fixadas: os ids que a pessoa fixou (#3363). Vêm antes de tudo; entre elas vale a mesma ordenação. Sem nenhum, a
  # consulta é a de sempre.
  # account: a ordenação por última mensagem só vale com a flag `last_message_sort` da conta (#3617). Sem conta, fica a
  # ordenação padrão.
  def self.apply(scope, sort_by, account: nil, fixadas: [])
    sort_method, sort_order = SORT_OPTIONS[sort_by] || SORT_OPTIONS[DEFAULT_SORT]
    if sort_method == 'sort_on_last_message_at' && !account&.feature_enabled?(:last_message_sort)
      sort_method, sort_order = SORT_OPTIONS.fetch(DEFAULT_SORT)
    end
    scope = scope.order(Arel::Nodes::Descending.new(Conversation.arel_table[:id].in(fixadas))) if fixadas.any?
    # Desempate por id na mesma direção: sem ele, conversas com o mesmo valor (mesma última atividade)
    # trocam de lugar entre consultas e a paginação repete ou pula conversas.
    scope.public_send(sort_method, sort_order).order(Conversation.arel_table[:id].public_send(sort_order))
  end
end
