# Saúde de uma sessão com proxy (#1516). Um IP ruim não some da lista da Webshare: a sessão fica alternando
# STARTING/WORKING no motor. Dois sinais, só de status do motor (nada de interpretar texto de log):
# - rodadas da reconciliação seguidas fora de WORKING (STARTING ou FAILED): UNSTABLE_ROUNDS. Só conta a sessão que
#   CAIU — estava WORKING na rodada anterior (ou já está numa sequência que começou assim). FAILED antiga, que nunca
#   esteve WORKING, não conta e não queima IP bom. Voltou a WORKING, zera;
# - quedas avisadas pelo webhook do Híbrido (conectado → conectando/falhou) dentro de DROP_WINDOW: MAX_DROPS.
# SCAN_QR_CODE é aparelho desvinculado, não proxy: zera a contagem e entra no resumo do dia (um aviso por dia).
# Contadores no Redis: com ele fora, nada é contado e nenhuma troca acontece (falha segura).
module WhatsappProxy::Health
  module_function

  UNSTABLE_STATUSES = %w[STARTING FAILED].freeze
  UNSTABLE_ROUNDS = 2
  MAX_DROPS = 3
  DROP_WINDOW = 30.minutes.to_i
  ROUNDS_TTL = 2.hours.to_i
  # Uma troca por instabilidade por sessão a cada 24 h: se continuar caindo, o problema não é o IP.
  SWAP_COOLDOWN = 24.hours.to_i
  DAY_TTL = 3.days.to_i

  # :unstable ou nil. previous: status da sessão na rodada anterior (nil quando desconhecido).
  def observe!(session_name, status, previous:)
    case status
    when 'WORKING'
      redis { ::Redis::Alfred.delete(rounds_key(session_name)) }
      back!(session_name)
    when 'SCAN_QR_CODE' then return unlinked!(session_name)
    when *UNSTABLE_STATUSES
      mark_off(session_name)
      rounds = count_round(session_name, previous)
    end
    :unstable if rounds.to_i >= UNSTABLE_ROUNDS || drops(session_name) >= MAX_DROPS
  end

  def count_round(session_name, previous)
    return unless previous == 'WORKING' || rounds(session_name).positive?

    count = redis { ::Redis::Alfred.incr(rounds_key(session_name)) }
    redis { ::Redis::Alfred.expire(rounds_key(session_name), ROUNDS_TTL) }
    count
  end

  def rounds(session_name)
    redis { ::Redis::Alfred.get(rounds_key(session_name)) }.to_i
  end

  # Desde quando a sessão está fora de WORKING (zera ao voltar). Quem segue fora depois de uma falha geral, ou nunca
  # esteve WORKING, não vira "instável" (precisa voltar a WORKING e cair de novo); passado OFF_LONG, só avisa.
  OFF_LONG = 24.hours
  # Renovado a cada rodada com o número fora (`track_off!`): uma queda de meses continua a mesma queda. Só vence para a sessão que
  # deixou de ser acompanhada.
  OFF_SINCE_TTL = 7.days.to_i

  def mark_off(session_name)
    redis { ::Redis::Alfred.set(off_since_key(session_name), Time.current.to_i.to_s, nx: true, ex: OFF_SINCE_TTL) }
  end

  # No começo de cada rodada, para todos, também em falha geral (#4278): sem isto, quem ficou preso nela parecia recém-caído.
  def track_off!(session_name, status)
    return back!(session_name) if status == 'WORKING'

    mark_off(session_name) if UNSTABLE_STATUSES.include?(status)
    fall_keys(session_name).each { |key| redis { ::Redis::Alfred.expire(key, OFF_SINCE_TTL) } }
  end

  # WORKING: a queda acabou, e a próxima começa do zero. Parar a sessão ou pedir QR não encerra a queda.
  def back!(session_name)
    [*fall_keys(session_name), restart_queued_key(session_name)].each { |key| redis { ::Redis::Alfred.delete(key) } }
  end

  def fall_keys(session_name)
    [off_since_key(session_name), restart_key(session_name), not_back_key(session_name)]
  end

  def off_since(session_name)
    since = redis { ::Redis::Alfred.get(off_since_key(session_name)) }
    Time.zone.at(since.to_i) if since.present?
  end

  def off_for?(session_name, duration)
    since = off_since(session_name)
    since.present? && since <= duration.ago
  end

  def off_for_long?(session_name)
    off_for?(session_name, OFF_LONG)
  end

  # Um reinício por queda da sessão presa com o IP respondendo (#4278), em dois passos:
  # - `claim_restart!`, ao agendar: um job na fila de cada vez. O job devolve a vaga quando termina (`release_restart!`), e a de um
  #   job perdido vence sozinha;
  # - `confirm_restart!`, no job, logo antes do comando: é o que gasta o reinício da queda, mesmo que a resposta se perca.
  # Os dois devolvem false com o Redis fora: sem contar, não reinicia.
  RESTART_QUEUED_TTL = 30.minutes.to_i

  def claim_restart!(session_name)
    claim(restart_queued_key(session_name), RESTART_QUEUED_TTL)
  end

  def release_restart!(session_name)
    redis { ::Redis::Alfred.delete(restart_queued_key(session_name)) }
  end

  def confirm_restart!(session_name)
    claim(restart_key(session_name), OFF_SINCE_TTL)
  end

  # Um aviso de "não voltou" por queda.
  def claim_not_back_alert!(session_name)
    claim(not_back_key(session_name), OFF_SINCE_TTL)
  end

  def claim(key, ttl)
    redis { ::Redis::Alfred.set(key, Time.current.to_i.to_s, nx: true, ex: ttl) } ? true : false
  end

  def restarted_at(session_name)
    at = redis { ::Redis::Alfred.get(restart_key(session_name)) }
    Time.zone.at(at.to_i) if at.present?
  end

  def restart_key(session_name)
    "whatsapp_proxy:restart:#{session_name}"
  end

  def restart_queued_key(session_name)
    "whatsapp_proxy:restart_queued:#{session_name}"
  end

  def not_back_key(session_name)
    "whatsapp_proxy:not_back:#{session_name}"
  end

  def off_since_key(session_name)
    "whatsapp_proxy:off_since:#{session_name}"
  end

  # pool: o plano da sessão (o webhook é do Híbrido: isp). Recurso desligado ou falha geral: não conta.
  def record_drop!(session_name, pool: 'isp')
    return unless WhatsappProxy::Assigner.feature_enabled?
    return if WhatsappProxy::Outage.active?(pool)

    count = redis { ::Redis::Alfred.incr(drops_key(session_name)) }
    redis { ::Redis::Alfred.expire(drops_key(session_name), DROP_WINDOW) } if count.to_i == 1
  end

  # true na primeira troca do dia por instabilidade; false quando já trocou (aí só avisa).
  def claim_swap!(session_name)
    redis { ::Redis::Alfred.set("whatsapp_proxy:unstable_swap:#{session_name}", '1', nx: true, ex: SWAP_COOLDOWN) } ? true : false
  end

  def swapped_today?(session_name)
    redis { ::Redis::Alfred.get("whatsapp_proxy:unstable_swap:#{session_name}") }.present?
  end

  def reset!(session_name)
    redis { ::Redis::Alfred.delete(rounds_key(session_name)) }
    redis { ::Redis::Alfred.delete(drops_key(session_name)) }
  end

  def drops(session_name)
    redis { ::Redis::Alfred.get(drops_key(session_name)) }.to_i
  end

  # Conta a sessão (uma vez por dia) no resumo de aparelhos desvinculados do dia.
  # Parada ou pedindo QR: não está "fora por falha" (zera o desde-quando).
  def clear_off!(session_name)
    redis { ::Redis::Alfred.delete(off_since_key(session_name)) }
  end

  def unlinked!(session_name, today: Date.current)
    reset!(session_name)
    clear_off!(session_name)
    first = redis { ::Redis::Alfred.set("whatsapp_proxy:unlinked:#{today}:#{session_name}", '1', nx: true, ex: DAY_TTL) }
    redis { ::Redis::Alfred.incr(unlinked_count_key(today)) && ::Redis::Alfred.expire(unlinked_count_key(today), DAY_TTL) } if first
    nil
  end

  # [data, quantidade] do dia anterior, uma vez só (o primeiro que pedir leva); nil quando não há o que avisar.
  def unlinked_summary!(today: Date.current)
    yesterday = today - 1
    count = redis { ::Redis::Alfred.get(unlinked_count_key(yesterday)) }.to_i
    return if count.zero?
    return unless redis { ::Redis::Alfred.set("whatsapp_proxy:unlinked_summary:#{yesterday}", '1', nx: true, ex: DAY_TTL) }

    [yesterday, count]
  end

  def unlinked_count_key(day)
    "whatsapp_proxy:unlinked_count:#{day}"
  end

  def rounds_key(session_name)
    "whatsapp_proxy:unstable_rounds:#{session_name}"
  end

  def drops_key(session_name)
    "whatsapp_proxy:drops:#{session_name}"
  end

  def redis
    yield
  rescue Redis::BaseError
    nil
  end
end
