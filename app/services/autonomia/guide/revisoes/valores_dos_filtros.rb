# Os filtros de um grupo (#4082) como a requisição os entrega, em texto, e só com valores que a tela conhece. O valor estranho
# não dá erro na lista: ela o ignora, e o grupo viraria a conta inteira. A recusa diz os valores que existem, para a IA acertar
# sozinha.
class Autonomia::Guide::Revisoes::ValoresDosFiltros
  Estranho = Class.new(StandardError)

  SIM_OU_NAO = %w[true false].freeze
  DE_CONVERSAS = {
    'assignee_type' => %w[me unassigned assigned all], 'conversation_type' => %w[mention participating unattended],
    'status' => [*Conversation.statuses.keys, 'all'].freeze, 'da_ia' => %w[1], 'no_funil' => %w[1], 'sem_grupos' => %w[0 1],
    'desde_dias' => %w[7 30 90], 'pasta' => [*ConversaCanal::PastaDoEmail::PASTAS, 'enviados'].freeze
  }.freeze
  DE_CARDS = {
    'result' => Crm::Cards::FilterQuery::RESULT_STATUSES, 'closed_in' => [Crm::Cards::FilterQuery::CLOSED_IN_THIS_MONTH].freeze,
    'responsible_kind' => Crm::Cards::SharedFilters::RESPONSIBLE_KINDS, 'follow_up_status' => %w[none pending overdue due],
    'priority' => Crm::Card.priorities.keys.freeze, 'action_group' => Crm::Cards::ActionGroups::KEYS.values.freeze,
    'origem' => Crm::Numeros::Origens::Classificador::ORIGENS, 'standalone' => SIM_OU_NAO, 'ai_pending' => SIM_OU_NAO,
    'waiting' => SIM_OU_NAO, 'mine' => SIM_OU_NAO
  }.freeze
  # Um número, ou vários separados por vírgula.
  NUMEROS = %w[inbox_id team_id esperando_min updated_within pipeline_id owner_id stage_id stage_ids label_ids value_min value_max score_min
               score_max stale_days].freeze
  LIGA = { 'true' => '1', 'false' => '0' }.freeze

  def initialize(filtros, conhecidos)
    @filtros = filtros.stringify_keys
    @conhecidos = conhecidos
  end

  # -> os filtros em texto, sem os vazios, ou `Estranho`.
  def conferidos
    @filtros.filter_map do |nome, valor|
      texto = em_texto(nome, valor)
      [nome, conferir(nome, texto)] if texto.present?
    end.to_h
  end

  private

  def em_texto(nome, valor)
    return valor.compact.map { |um| em_texto(nome, um) } if valor.is_a?(Array) && valor.many?

    texto = Array(valor).first.to_s.strip
    @conhecidos[nome]&.include?('1') ? ligado(nome, texto) : texto
  end

  # "da_ia": true é o "1" da tela, e desligado é sem o filtro.
  def ligado(nome, texto)
    na_tela = LIGA.fetch(texto, texto)
    na_tela unless na_tela == '0' && @conhecidos[nome].exclude?('0')
  end

  def conferir(nome, texto)
    aceitos = @conhecidos[nome]
    raise Estranho, "#{nome} pede um número, e veio #{texto}." if NUMEROS.include?(nome) && !numeros?(texto)
    raise Estranho, "#{nome} não tem o valor #{texto}. Os que existem: #{aceitos.join(', ')}." if aceitos && !conhecido?(nome, texto)

    texto
  end

  # Vários de uma vez, só o status da conversa: os outros a tela lê um por vez.
  def conhecido?(nome, texto)
    return @conhecidos[nome].include?(texto) unless texto.is_a?(Array)

    nome == 'status' && (texto - Conversation.statuses.keys).empty?
  end

  def numeros?(texto)
    Array(texto).flat_map { |um| um.split(',') }.all? { |um| Integer(um.strip, 10, exception: false) }
  end
end
