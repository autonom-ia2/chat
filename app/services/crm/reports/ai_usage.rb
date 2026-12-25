class Crm::Reports::AiUsage < Crm::Reports::BaseReport
  include Crm::Reports::AiUsage::Valores

  HISTORY_PER_PAGE = 25
  GROUP_BY_OPTIONS = %w[hour day].freeze
  RESOURCE_FEATURES = {
    'Organizar cards' => %w[avaliacao_card raio_x_etapa passagem_revalidada],
    'Lembretes de retorno' => %w[follow_up follow_up_saida],
    'Criação de e-mail' => %w[email], 'Resumos' => %w[resumo resumo_reuniao],
    'Assistente de respostas' => %w[copilot agente_resposta agente_teste agente_prova_do_ajuste agente_resposta_volta],
    'Agendamento' => %w[sugestao_horario convite aviso_modelo aviso_redacao],
    'Mídia' => %w[midia], 'Campanhas' => %w[campanha_opt_out], 'Contato pelo e-mail' => %w[contato_pelo_email],
    'Base de conhecimento' => %w[kb_revisao kb_instrucao],
    'Construtor de agente' => %w[agente_builder agente_builder_coleta agente_builder_fechamento agente_builder_ajuste agente_builder_conferencia
                                 agente_prova_juiz],
    'SLA' => %w[sla], 'Assunto da conversa' => %w[assunto assunto_revisao], 'Anúncios da Meta' => %w[anuncios_meta],
    'Guia da Plataforma' => %w[guia guia_midia guia_revisao guia_tarefa guia_voz],
    'Modelos do WhatsApp' => %w[modelo_redacao modelo_fora_da_janela modelo_compativel],
    'Painel de desempenho' => %w[painel_leitura], 'Prospecção' => %w[prospeccao_frase],
    'Automações' => %w[automacao_decidir automacao_extrair automacao_escrever automacao_resumir automacao_para_cada automacao_testar],
    'Ferramentas prontas' => %w[agente_ferramenta_experimente],
    'Carteira de seguros' => %w[carteira_leitor carteira_palavras carteira_coberturas carteira_parcelas carteira_procura],
    'Ligações com IA' => %w[agente_voz agente_voz_preparo], 'Notas para o agente' => %w[agente_nota],
    'Memória do cliente' => %w[agente_historico]
  }.freeze
  FEATURE_RESOURCES = RESOURCE_FEATURES.each_with_object({}) do |(resource, features), memo|
    features.each { |feature| memo[feature] = resource }
  end.freeze

  def self.resource_for_feature(feature, log_unknown: false)
    FEATURE_RESOURCES[feature.to_s] || unknown_resource(feature, log_unknown: log_unknown)
  end

  def self.unknown_resource(feature, log_unknown:)
    Rails.logger.warn("[crm][ai][usage] unmapped feature=#{feature}") if log_unknown
    'Outros'
  end

  # O que roda na nossa chave não é gasto da conta (#4085): fica fora do dinheiro, dos recursos e da economia, e aparece
  # em `por_nossa_conta`, só com o número de usos. O uso antigo de que não se sabe quem pagou conta como uso e vem sem valor.
  # O total de usos conta todos.
  #
  # `com_valores: false` (#1969): who sees AI usage but not the account's costs (no financial_view) gets counts and
  # tokens only, without money, exchange rate or cache savings.
  def initialize(com_valores: false, **)
    super(**)
    @com_valores = com_valores
  end

  def perform
    {
      account: { id: account.id, name: account.name },
      period: { since: since.iso8601, until: until_time.iso8601, group_by: group_by, timezone: zone.tzinfo.name },
      com_valores: @com_valores,
      exchange_rate: (exchange_rate_payload if @com_valores),
      totals: totals_payload,
      spend_by_resource: spend_by_resource,
      por_nossa_conta: { usage_count: usage_scope.por_nossa_conta.count },
      time_series: time_series,
      history: history_payload
    }.compact
  end

  private

  # Marco de "reset do cronômetro" da Gestão de IA: piso de EXIBIÇÃO via ENV CRM_AI_USAGE_BASELINE_AT
  # (iso8601). Ausente → sem piso (idêntico ao anterior). Nada é apagado; ajustar/remover a ENV
  # restaura a janela completa. Esconde a telemetria pré-fix de custo/cache que poluía as médias. O marco é da
  # instalação: lido no relógio do servidor, não no fuso da conta (#1876).
  def since
    [first_day || super, parse_time(ENV['CRM_AI_USAGE_BASELINE_AT'].presence, in_zone: Time.zone)].compact.max
  end

  # `last_days` conta os dias inteiros da conta, com o de hoje: 1 é hoje, 7 é hoje e os seis de antes. Assim a tela não
  # precisa saber o fuso, e o mesmo dia tem o mesmo gasto na semana e no mês.
  def first_day
    days = params[:last_days].to_i
    return unless days.positive?

    @first_day ||= now.beginning_of_day - ([days, MAX_RANGE_DAYS].min - 1).days
  end

  def usage_scope
    @usage_scope ||= begin
      scope = Crm::AiUsageEvent.for_account(account.id).since(since).where('created_at <= ?', until_time)
      params[:pipeline_id].present? ? scope.where(pipeline_id: params[:pipeline_id]) : scope
    end
  end

  def group_by
    GROUP_BY_OPTIONS.include?(params[:group_by].to_s) ? params[:group_by].to_s : 'day'
  end

  def totals_payload
    count = usage_scope.count
    return { usage_count: count } unless mostra_valores?

    spend_usd = paid_scope.sum(:cost_estimate)
    paid_count = paid_scope.count
    savings_usd = cache_savings_usd
    full_cost = spend_usd.to_d + savings_usd

    {
      usage_count: count,
      paid_count: paid_count,
      sem_valor_count: sem_saber_scope.count,
      period_spend: money_payload(spend_usd),
      average_cost: money_payload(paid_count.zero? ? 0 : spend_usd.to_d / paid_count),
      cache_savings: money_payload(savings_usd),
      cache_savings_pct: full_cost.zero? ? 0.0 : percentage(savings_usd / full_cost)
    }
  end

  def spend_by_resource
    grouped = accumulate_resource_totals
    order = mostra_valores? ? :cost_usd : :usage_count
    grouped.sort_by { |_resource, data| -data[order] }.map { |resource, data| serialize_resource(resource, data) }
  end

  def accumulate_resource_totals
    grouped = Hash.new { |memo, key| memo[key] = empty_resource_totals }
    Crm::AiUsageEvent.spend_by_feature(resource_scope).each do |feature, data|
      resource = self.class.resource_for_feature(feature, log_unknown: true)
      add_feature_totals(grouped[resource], data)
    end
    grouped
  end

  # Sem valores a mostrar, os usos por recurso, inclusive os que não se sabe quem pagou.
  def resource_scope
    mostra_valores? ? paid_scope : usage_scope.fora_da_nossa_conta
  end

  def add_feature_totals(totals, data)
    totals[:usage_count] += data[:calls].to_i
    totals[:input_tokens] += data[:input_tokens].to_i
    totals[:cached_tokens] += data[:cached_tokens].to_i
    totals[:output_tokens] += data[:output_tokens].to_i
    totals[:cost_usd] += data[:cost].to_d
  end

  def serialize_resource(resource, data)
    data.except(:cost_usd).merge(resource: resource).merge(money_payload(data[:cost_usd]))
  end

  def time_series
    costs = mostra_valores? ? paid_scope.group(bucket_expression).sum(:cost_estimate) : {}
    sem_valor = sem_saber_scope.group(bucket_expression).count
    usage_scope.group(bucket_expression).count.sort_by { |bucket, _count| bucket.to_s }.map do |bucket, count|
      custo = costs[bucket] || (0 unless sem_valor.key?(bucket))
      { timestamp: bucket_timestamp(bucket), usage_count: count }.merge(custo ? money_payload(custo) : {})
    end
  end

  def history_payload
    paginated = history_scope.page(page).per(HISTORY_PER_PAGE)
    {
      page: page,
      per_page: HISTORY_PER_PAGE,
      total_count: paginated.total_count,
      rows: paginated.map { |event| history_row(event) }
    }
  end

  def history_row(event)
    {
      id: event.id,
      created_at: event.created_at.in_time_zone(zone).iso8601,
      resource: self.class.resource_for_feature(event.feature),
      account: { id: account.id, name: account.name },
      input_tokens: event.input_tokens,
      cached_tokens: event.cached_tokens,
      output_tokens: event.output_tokens,
      total_tokens: event.input_tokens.to_i + event.output_tokens.to_i
    }.merge(quem_pagou(event))
  end

  def history_scope
    usage_scope
      .select(:id, :feature, :model, :chave, :input_tokens, :cached_tokens, :output_tokens, :cost_estimate, :created_at, :pipeline_id)
      .order(created_at: :desc, id: :desc)
  end

  def page
    @page ||= [params[:page].to_i, 1].max
  end

  # O dia e a hora são os da conta. `created_at` fica em UTC sem fuso; o corte devolve o instante em que o dia dela começa.
  def bucket_expression
    local_zone = Crm::AiUsageEvent.connection.quote(zone.tzinfo.name)
    Arel.sql("date_trunc('#{group_by}', crm_ai_usage_events.created_at AT TIME ZONE 'UTC', #{local_zone})")
  end

  def bucket_timestamp(bucket)
    case bucket
    when Time
      bucket.utc.iso8601
    when DateTime
      bucket.to_time.utc.iso8601
    else
      Time.zone.parse(bucket.to_s).utc.iso8601
    end
  end

  def empty_resource_totals
    {
      usage_count: 0,
      input_tokens: 0,
      cached_tokens: 0,
      output_tokens: 0,
      cost_usd: 0.to_d
    }
  end
end
