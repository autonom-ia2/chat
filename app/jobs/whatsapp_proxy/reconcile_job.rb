# Mantém cada número no IP certo (#1516). A cada rodada lê as sessões do motor UMA vez e cada plano da Webshare UMA vez;
# o que fazer com cada atribuição é decidido por WhatsappProxy::Triage (caminhos tristes documentados lá) e a falha
# geral por WhatsappProxy::Outage. Aqui: agenda a troca no motor (WhatsappProxy::ApplyJob, com espera e volta).
# - No máximo MAX_CHANGES mudanças agendadas por rodada; sessões em recuo nem entram na conta. Urgente sai já; o resto sai
#   espaçado (SPACING); número irmão WORKING num IP em quarentena, no máximo 1 por rodada.
# - Número fora do ar com o IP sumido, sem resposta ou diferente do que o motor usa (MASS_REASONS, #4278) tem conta própria,
#   MASS_CHANGES por rodada: numa troca em massa da Webshare, 5 por rodada deixavam dezenas de números fora por horas. Saem
#   MASS_GROUP por minuto. A troca de quem está fora é curta (três pedidos ao motor, sem esperar a sessão voltar), então a fila
#   `low` não prende. O que limita é religar sessões no motor e pedir a lista à Webshare, uma vez por troca. 30 saem em 6
#   minutos, antes da rodada seguinte.
# - Sem IP livre na fatia (#3451) não é falha do motor: nada de recuo nem de vaga gasta; a troca sai na primeira rodada
#   com IP livre e, enquanto isso, um alerta por plano (`sem_ip_para_trocar`, 1 por hora) diz quantos números esperam IP,
#   quantos estão fora do ar e quantos estão sem proxy (saindo pelo IP do servidor). Urgente só com algum destes dois.
# - Instável: WhatsappProxy::UnstableSwap (quarentena só com destino, teto diário, uma por sessão por dia).
# - Erro de um plano da Webshare não para o outro; erro repetido vira alerta `webshare_indisponivel`.
# - O status desta rodada é sempre guardado (base da próxima).
class WhatsappProxy::ReconcileJob < ApplicationJob
  queue_as :scheduled_jobs

  MAX_CHANGES = 5
  SPACING = 2.minutes
  MASS_REASONS = %i[gone dead_ip drift].freeze
  MASS_CHANGES = 30
  MASS_GROUP = 5
  MASS_SPACING = 1.minute
  PLAN_ERROR_WINDOW = 1.hour.to_i

  def perform
    @assigner = WhatsappProxy::Assigner.new(pace: WhatsappProxy::Probe::JOB)
    return unless @assigner.enabled?

    summarize_unlinked
    managed = managed_assignments
    @outage = WhatsappProxy::Outage.new(engine_sessions, managed, previous: WhatsappProxy::Outage.previous)
    @assigner.use_engine_sessions(engine_sessions)
    @outage.evaluate!
    pending = triage(managed)
    warn_mass_change(pending, managed)
    scheduled = schedule(pick(ready(pending)))
    warn_waiting_for_ip
    forget_plan_errors
    Rails.logger.info("[whatsapp_proxy] reconciliação: agendadas=#{scheduled}")
  rescue Waha::Client::Error => e
    Rails.logger.warn("[whatsapp_proxy] reconciliação sem o motor: #{e.class}")
  ensure
    WhatsappProxy::Outage.remember!(@engine_sessions) if @engine_sessions
  end

  private

  def engine_sessions
    @engine_sessions ||= Array(Waha::Client.new.list_sessions(all: true))
  end

  def sessions_by_name
    @sessions_by_name ||= engine_sessions.index_by { |session| session['name'] }
  end

  # Atribuições que o código cuida e cujo número ainda tem caixa; as sem dono são apagadas (IP volta ao plano).
  def managed_assignments
    WhatsappProxy::Assignment.managed.order(:assigned_at).to_a.select do |assignment|
      next true if WhatsappProxy::SessionOwner.find(assignment.session_name)

      Rails.logger.warn("[whatsapp_proxy] session=#{assignment.session_name} sem caixa: atribuição apagada")
      assignment.destroy!
      false
    end
  end

  # [[assignment, motivo, urgente?]] — um plano com erro na Webshare fica de fora; o outro segue.
  def triage(managed)
    decide = WhatsappProxy::Triage.new(assigner: @assigner, outage: @outage, sessions: sessions_by_name)
    decide.start!(managed)
    managed.filter_map do |assignment|
      next if failed_pools.include?(assignment.pool)

      decision = decide.call(assignment)
      [assignment, *decision] if decision
    rescue Webshare::Client::Error => e
      plan_failed!(assignment.pool, e)
      nil
    end
  end

  # Instável sem como trocar hoje (já trocou, teto, sem destino, motor ilegível) sai ANTES do corte das vagas.
  def ready(pending)
    swap = WhatsappProxy::UnstableSwap.new(@assigner)
    pending.select { |(assignment, reason, _urgent)| reason != :unstable || swap.ready?(assignment) }
  end

  # Urgentes primeiro; no máximo um irmão WORKING de IP em quarentena. O corte é em `schedule`.
  def pick(pending)
    sibling_taken = false
    ordered = pending.sort_by.with_index { |(_assignment, _reason, urgent), index| [urgent ? 0 : 1, index] }
    ordered.select do |(_assignment, reason, _urgent)|
      next true unless reason == :quarantined_working
      next false if sibling_taken

      sibling_taken = true
    end
  end

  def schedule(ordered)
    spaced = 0
    mass, others = ordered.partition { |(_assignment, reason, urgent)| urgent && MASS_REASONS.include?(reason) }
    schedule_up_to(MASS_CHANGES, mass) { |position, _urgent| (position / MASS_GROUP) * MASS_SPACING } +
      schedule_up_to(MAX_CHANGES, others) { |_position, urgent| urgent ? 0 : (spaced += 1) * SPACING }
  end

  # Quem não pôde ser preparado (sem IP livre, recusa) não gasta vaga. O bloco diz quanto esperar.
  def schedule_up_to(limit, changes)
    scheduled = 0
    changes.each do |(assignment, reason, urgent)|
      break if scheduled >= limit
      next unless schedulable?(assignment, reason)

      scheduled += 1 if enqueue_change(assignment, reason, yield(scheduled, urgent))
    end
    scheduled
  end

  # Prepara a troca (IP novo atribuído); registro recusado ou plano com erro não param a rodada.
  def schedulable?(assignment, reason)
    failed_pools.exclude?(assignment.pool) && prepare(assignment, reason)
  rescue ActiveRecord::RecordInvalid => e
    WhatsappProxy::Alert.notify!('atribuicao_invalida', "session=#{assignment.session_name}: atribuição recusada (#{e.class})",
                                 level: :error, session: assignment.session_name)
    false
  rescue Webshare::Client::Error => e
    plan_failed!(WhatsappProxy::SessionOwner.find(assignment.session_name)&.pool || assignment.pool, e)
    false
  end

  def enqueue_change(assignment, reason, wait)
    return enqueue_apply(assignment, reason, wait) unless reason == :restart

    WhatsappProxy::RestartJob.set(wait: wait).perform_later(assignment.session_name)
    true
  end

  # Não se chama `enqueue`: isso sobrescreveria o do ActiveJob e quebraria o cron (#1075). O motivo vai só na troca por IP sem
  # resposta, a única em que ele muda o que o job faz.
  def enqueue_apply(assignment, reason, wait)
    assignment.reload.scheduled!
    motivo = [WhatsappProxy::ApplyJob::DEAD_IP] if reason == :dead_ip
    WhatsappProxy::ApplyJob.set(wait: wait).perform_later(assignment.session_name, *motivo)
    true
  rescue ActiveRecord::RecordNotFound
    false
  end

  # Atribui o IP novo antes de agendar a troca. Sem IP livre que responda: espera, sem recuo (entra no alerta da rodada). Outro nil
  # do Assigner (motor fora, proxy externo) conta como falha (recuo).
  def prepare(assignment, reason)
    return WhatsappProxy::Health.claim_restart!(assignment.session_name) if reason == :restart
    return WhatsappProxy::UnstableSwap.new(@assigner).call(assignment) if reason == :unstable

    owner = WhatsappProxy::SessionOwner.find(assignment.session_name)
    return true if @assigner.resolve(assignment.session_name, owner, @assigner.pool(owner.pool))
    return wait_for_ip(assignment, owner) if @assigner.waiting_for_ip?(assignment.session_name)

    assignment.reload.apply_failed!
    false
  end

  def waiting_for_ip
    @waiting_for_ip ||= []
  end

  def wait_for_ip(assignment, owner)
    waiting_for_ip << { pool: owner.pool, name: assignment.session_name, without_proxy: assignment.pending? }
    false
  end

  # Um alerta por plano com os números que precisam de IP e não acharam. "Fora do ar": o motor não os mostra WORKING.
  # "Sem proxy": a caixa nasceu sem IP e sai pelo do servidor. Só número em WORKING com proxy (troca desejada, não
  # urgente) não é urgente.
  def warn_waiting_for_ip
    waiting_for_ip.group_by { |entry| entry[:pool] }.each do |pool, list|
      names = list.pluck(:name)
      stopped = names.count { |name| sessions_by_name.dig(name, 'status').to_s != 'WORKING' }
      without_proxy = list.count { |entry| entry[:without_proxy] }
      WhatsappProxy::Alert.notify!('sem_ip_para_trocar', "plano #{pool}: #{names.size} número(s) precisam de IP novo e não há IP " \
                                                         "livre que responda na fatia desta stack (#{stopped} fora do ar, #{without_proxy} sem " \
                                                         "proxy: #{names.join(', ')}). A troca sai sozinha quando houver IP: " \
                                                         'amplie a fatia ou compre IPs.',
                                   level: stopped.positive? || without_proxy.positive? ? :error : :warning,
                                   pool: pool, count: names.size, stopped: stopped, without_proxy: without_proxy)
    end
  end

  def failed_pools
    @failed_pools ||= []
  end

  # No fim da rodada: só o plano cuja lista a Webshare respondeu de fato zera a contagem de erros seguidos.
  def forget_plan_errors
    responded = WhatsappProxy::Assignment::POOLS.select { |pool| @assigner.pool(pool).fetched? } - failed_pools
    responded.each { |pool| ::Redis::Alfred.delete("whatsapp_proxy:plan_errors:#{pool}") }
  rescue Redis::BaseError
    nil
  end

  # Erro de lista/plano (inclusive 401/429): o plano sai desta rodada (uma contagem por rodada); erro em duas rodadas
  # seguidas (sem rodada boa no meio), alerta.
  def plan_failed!(pool, error)
    return if failed_pools.include?(pool)

    failed_pools << pool
    Rails.logger.warn("[whatsapp_proxy] plano #{pool} indisponível nesta rodada: #{error.message}")
    key = "whatsapp_proxy:plan_errors:#{pool}"
    count = ::Redis::Alfred.incr(key)
    ::Redis::Alfred.expire(key, PLAN_ERROR_WINDOW)
    return if count.to_i < 2

    WhatsappProxy::Alert.notify!('webshare_indisponivel', "plano #{pool}: #{count} erros seguidos da Webshare (#{error.message})",
                                 level: :error, pool: pool, count: count)
  rescue Redis::BaseError
    nil
  end

  def warn_mass_change(pending, managed)
    gone = pending.count { |(_assignment, reason)| reason == :gone }
    return unless gone * 2 > managed.size

    WhatsappProxy::Alert.notify!('troca_em_massa', "#{gone} de #{managed.size} IPs atribuídos sumiram da lista da Webshare. " \
                                                   "Quem está fora do ar troca primeiro, até #{MASS_CHANGES} por rodada.",
                                 level: :error, count: gone, total: managed.size)
  end

  def summarize_unlinked
    day, count = WhatsappProxy::Health.unlinked_summary!
    return if day.nil?

    WhatsappProxy::Alert.notify!('aparelho_desvinculado', "#{count} sessão(ões) pediram QR em #{day} (aparelho desvinculado; " \
                                                          'não é o proxy, nada foi trocado)', count: count, date: day.to_s)
  end
end
