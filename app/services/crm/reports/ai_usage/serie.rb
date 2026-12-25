# O gráfico do uso de IA (#4231): cada uso no dia, ou na hora, em que aconteceu no fuso da conta.
module Crm::Reports::AiUsage::Serie
  private

  def time_series
    costs = mostra_valores? ? paid_scope.group(bucket_expression).sum(:cost_estimate) : {}
    sem_valor = sem_saber_scope.group(bucket_expression).count
    empty_buckets.merge(usage_scope.group(bucket_expression).count).sort.map do |bucket, count|
      custo = costs[bucket] || (0 unless sem_valor.key?(bucket))
      { timestamp: bucket_timestamp(bucket), usage_count: count }.merge(custo ? money_payload(custo) : {})
    end
  end

  # O dia e a hora são os da conta. `created_at` fica em UTC sem fuso; o corte devolve o instante em que o dia dela começa.
  def bucket_expression
    local_zone = Crm::AiUsageEvent.connection.quote(zone.tzinfo.name)
    Arel.sql("date_trunc('#{group_by}', crm_ai_usage_events.created_at AT TIME ZONE 'UTC', #{local_zone})")
  end

  # Pedindo por dias, o dia (ou a hora) sem uso vem com zero: sem ele, o gráfico pularia o dia sem dizer nada.
  def empty_buckets
    return {} unless first_day

    first = since.in_time_zone(zone)
    return (first.to_date..now.to_date).to_h { |date| [date.in_time_zone(zone).utc, 0] } if group_by == 'day'

    hours = ((now.beginning_of_hour - first.beginning_of_hour) / 1.hour).to_i
    (0..hours).to_h { |hour| [(first.beginning_of_hour + hour.hours).utc, 0] }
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
end
