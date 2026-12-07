# Troca o proxy de uma sessão já existente no motor (WAHA comum ou Híbrido) — #1516. O motor reinicia a sessão ao
# receber a configuração nova, então a troca segue o padrão do backfill (Waha::ExistingInboxMigrationExecutor):
#   cópia da configuração atual → PUT só com `config` (sem a chave `apps`: o motor mantém os apps) → espera WORKING
#   (até ~3 min) com o MESMO número conectado (me.id, não o nome da sessão: números antigos sem o 9 diferem), a mesma
#   quantidade de apps e o proxy gravado. Falhou: regrava a configuração anterior e devolve :rolled_back; se nem a volta
#   der certo, :rollback_failed (o motor ficou com o proxy novo; alerta urgente `volta_falhou`).
# Sessão pedindo QR (aparelho desvinculado) ou parada (STOPPED, desligada de propósito) nunca é tocada: :refused. A exceção
# é a caixa parada esperando IP (`start_stopped`, #3451): grava o proxy, confere e só então liga.
# Sessão que JÁ estava fora de WORKING (STARTING/FAILED, IP morto): sucesso = PUT aceito e proxy gravado conferido no
# GET; não exige voltar a WORKING e nunca faz volta (voltar para o IP morto não ajuda). Falhou: :failed.
# A configuração nova é a do motor com só o bloco `proxy` trocado (o motor guarda só as chaves que conhece).
# Leituras com timeout curto (READ_TIMEOUT), para o pior caso caber na trava do ApplyJob.
class WhatsappProxy::SessionUpdater
  VerificationError = Class.new(StandardError)
  WORKING = 'WORKING'.freeze
  UNTOUCHABLE = %w[SCAN_QR_CODE STOPPED].freeze
  HEALTH_ATTEMPTS = 36
  HEALTH_INTERVAL = 5
  READ_TIMEOUT = 8

  def initialize(client: Waha::Client.new, sleeper: ->(seconds) { sleep(seconds) },
                 health_attempts: HEALTH_ATTEMPTS, health_interval: HEALTH_INTERVAL)
    @client = client
    @sleeper = sleeper
    @health_attempts = health_attempts
    @health_interval = health_interval
  end

  # :applied quando o motor confirmou a troca; :rolled_back quando voltou à configuração anterior; :rollback_failed
  # quando nem a volta foi aceita; :refused quando a sessão não pode ser tocada; :failed (sessão que já estava fora)
  # quando o proxy não foi gravado; :not_started quando a caixa esperando IP não ligou.
  def apply!(session_name, proxy, before: nil, start_stopped: false)
    before ||= @client.get_session(session_name, timeout: READ_TIMEOUT)
    return start_held(session_name, proxy, before) if start_stopped && before['status'].to_s == 'STOPPED'
    return refuse(session_name, before['status']) if UNTOUCHABLE.include?(before['status'].to_s)
    return repair_off_session(session_name, proxy, before) unless before['status'] == WORKING

    apply_working!(session_name, proxy, before)
  end

  private

  def apply_working!(session_name, proxy, before)
    snapshot = { config: before['config'].to_h.deep_dup, me: me_id(before), apps: Array(@client.list_apps(session_name)).size }
    @client.update_session(session_name, config: snapshot[:config].merge('proxy' => proxy.to_session_config.stringify_keys))
    verify!(session_name, proxy, snapshot)
    :applied
  rescue Waha::Client::Error, VerificationError => e
    raise if snapshot.nil?

    rollback!(session_name, snapshot, e)
  end

  # Sem o proxy conferido no motor, ou sem o motor aceitar ligar, devolve :not_started: a atribuição volta a pendente (a caixa
  # continua esperando, segura) e a reconciliação tenta de novo, com recuo.
  def start_held(session_name, proxy, before)
    return :not_started unless repair_off_session(session_name, proxy, before) == :applied

    @client.start_session(session_name, proxy_conferido: true)
    :applied
  rescue Waha::Client::Error => e
    Rails.logger.warn("[whatsapp_proxy] session=#{session_name} (esperando IP): não ligou depois do proxy (#{e.class})")
    :not_started
  end

  def repair_off_session(session_name, proxy, before)
    config = before['config'].to_h.deep_dup.merge('proxy' => proxy.to_session_config.stringify_keys)
    @client.update_session(session_name, config: config)
    current = @client.get_session(session_name, timeout: READ_TIMEOUT)
    return :applied if WhatsappProxy::Server.same?(current.dig('config', 'proxy', 'server'), proxy.server)

    Rails.logger.warn("[whatsapp_proxy] session=#{session_name} (fora de WORKING): proxy não gravado no motor")
    :failed
  rescue Waha::Client::Error => e
    Rails.logger.warn("[whatsapp_proxy] session=#{session_name} (fora de WORKING): troca não aceita (#{e.class})")
    :failed
  end

  def refuse(session_name, status)
    Rails.logger.warn("[whatsapp_proxy] session=#{session_name} em #{status}: troca de proxy recusada (não é o proxy)")
    :refused
  end

  def verify!(session_name, proxy, snapshot)
    current = wait_for_working!(session_name)
    raise VerificationError, 'number_changed' if snapshot[:me].present? && me_id(current) != snapshot[:me]
    raise VerificationError, 'apps_changed' if Array(@client.list_apps(session_name)).size != snapshot[:apps]
    raise VerificationError, 'proxy_not_saved' unless WhatsappProxy::Server.same?(current.dig('config', 'proxy', 'server'), proxy.server)
  end

  def wait_for_working!(session_name)
    @health_attempts.times do |attempt|
      current = @client.get_session(session_name, timeout: READ_TIMEOUT)
      return current if current['status'] == WORKING

      @sleeper.call(@health_interval) if attempt < @health_attempts - 1
    end
    raise VerificationError, 'session_did_not_return_to_working'
  end

  def rollback!(session_name, snapshot, error)
    reason = error.is_a?(VerificationError) ? error.message : error.class.name
    Rails.logger.warn("[whatsapp_proxy] troca de proxy desfeita session=#{session_name} (#{reason})")
    @client.update_session(session_name, config: snapshot[:config])
    :rolled_back
  rescue Waha::Client::Error => e
    WhatsappProxy::Alert.notify!('volta_falhou', "session=#{session_name}: a configuração anterior não foi regravada (#{e.class})",
                                 level: :error, session: session_name)
    :rollback_failed
  end

  def me_id(session)
    session.dig('me', 'id').to_s.presence
  end
end
