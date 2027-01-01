# Proxy da Webshare por número de WhatsApp não oficial (#1516). Regra do Rodrigo (14/10):
# - o tipo da sessão escolhe o plano: Híbrido → isp (Static Residential), WAHA comum → datacenter; sempre IP do Brasil;
# - um IP por CONTA, até N números por IP (WHATSAPP_PROXY_MAX_NUMBERS_PER_IP, padrão 3): número novo reaproveita o IP da
#   conta que ainda tem vaga; senão pega um IP livre (São Paulo primeiro). Duas contas nunca no mesmo IP;
# - IP livre = da fatia desta stack, fora da tabela e fora do que o próprio motor já usa (proxy posto à mão sem registro);
# - IP novo só é gravado depois de responder a um teste feito pelo motor (#4278, WhatsappProxy::Probe); "não sei" não impede;
# - número importado (proxy posto à mão) só muda de plano/conta com WHATSAPP_PROXY_AUTO_MIGRATE=true; IP morto se troca.
# `for` devolve o proxy da sessão ou nil (recurso desligado, sem chave, sessão sem dono, API ou motor fora, plano sem IP
# livre, proxy externo, erro inesperado). O recurso só liga com WHATSAPP_PROXY_ENABLED=true.
# A credencial só existe no Webshare::Proxy em memória: nada de usuário/senha em banco, Redis ou log.
class WhatsappProxy::Assigner
  include WhatsappProxy::IpChoice

  def self.feature_enabled?
    ENV.fetch('WHATSAPP_PROXY_ENABLED', 'false') == 'true'
  end

  # O IP atribuído continua servindo: na lista, válido, do Brasil e na fatia da stack.
  def self.listed(pool, assignment)
    pool.candidates.find { |proxy| proxy.address == assignment.proxy_address && proxy.port == assignment.proxy_port }
  end

  # O IP escolhido que ainda não foi testado: volta de dentro da trava para o teste sair fora dela.
  Untested = Struct.new(:proxy)

  # pace: o ritmo dos testes de IP. O padrão é o da tela; job e rake passam WhatsappProxy::Probe::JOB.
  def initialize(engine: Waha::Client.new, pools: {}, pace: WhatsappProxy::Probe::SCREEN)
    @engine = engine
    @pools = pools.transform_keys(&:to_s)
    @pace = pace
    @probes = {}.compare_by_identity
  end

  def pool(name)
    @pools[name.to_s] ||= WhatsappProxy::Pool.new(name)
  end

  # Os testes de IP de um plano nesta rodada. Depende da lista de sessões do motor já lida.
  def probe(pool)
    @probes[pool] ||= WhatsappProxy::Probe.new(engine: @engine, pool: pool, sessions: @engine_list, pace: @pace)
  end

  def enabled?
    self.class.feature_enabled? && pool('isp').configured?
  end

  def for(session_name)
    return unless ready?(session_name)

    owner = WhatsappProxy::SessionOwner.find(session_name)
    return warn_nil('sessão sem caixa conhecida', session_name) if owner.nil?

    resolve(session_name, owner, pool(owner.pool)).tap { |proxy| warn_exhausted(session_name, owner) if proxy.nil? }
  rescue Webshare::Client::Error => e
    warn_nil("lista da Webshare indisponível (#{e.message})", session_name)
  rescue StandardError => e
    warn_nil("falha inesperada (#{e.class})", session_name)
  end

  # Mesma decisão de `for`, com o dono já conhecido (a reconciliação busca cada plano uma vez por rodada).
  # Webshare e motor são consultados ANTES da trava; dentro dela só a tabela. O teste do IP escolhido também sai fora dela, e a
  # escolha é refeita lá dentro: se alguém pegou o IP nesse meio-tempo, sai outro.
  def resolve(session_name, owner, pool)
    exhausted.delete(session_name)
    unanswered.delete(session_name)
    pool.proxies
    in_engine = engine_sessions(session_name)
    @pace[:rounds].times do
      result = settle(session_name, owner, pool, in_engine)
      return result unless result.is_a?(Untested)

      probe(pool).test!([result.proxy, *extras(session_name, pool, in_engine, result.proxy)])
    end
    result = settle(session_name, owner, pool, in_engine)
    result.is_a?(Untested) ? no_answer!(session_name, pool) : result
  end

  # O último `resolve` desta sessão não achou IP livre na fatia (#3451). Não é falha do motor: a reconciliação não põe a
  # sessão em recuo, e a troca sai sozinha na primeira rodada com IP livre.
  def exhausted?(session_name)
    exhausted.include?(session_name)
  end

  # Sem IP agora: nenhum livre, ou nenhum dos testados respondeu (#4278). Espera a próxima rodada, sem recuo.
  def waiting_for_ip?(session_name)
    exhausted?(session_name) || unanswered.include?(session_name)
  end

  # O motor recebeu este proxy e a troca foi conferida: guarda o HMAC da credencial (para notar troca de usuário/senha
  # no mesmo IP) e zera o recuo.
  def mark_applied!(session_name, proxy)
    WhatsappProxy::Assignment.find_by(session_name: session_name, proxy_address: proxy.address)&.applied!(proxy.credential_digest)
  end

  # O motor já estava com este proxy (sem PUT): registra a credencial; o recuo de falhas anteriores fica.
  def mark_confirmed!(session_name, proxy)
    WhatsappProxy::Assignment.find_by(session_name: session_name, proxy_address: proxy.address)&.confirmed!(proxy.credential_digest)
  end

  # Há para onde mover o número, sem `excluding`? Só leitura (nada gravado): a reconciliação usa antes de pôr um IP em
  # quarentena, para não pôr e tirar a cada rodada quando o plano está sem IP livre. :engine_down quando o motor não
  # listou as sessões (não dá para saber).
  def destination?(session_name, owner, excluding:)
    pool = pool(owner.pool)
    in_engine = engine_sessions(session_name)
    return :engine_down if in_engine.nil?

    others = WhatsappProxy::Assignment.where.not(session_name: session_name)
    candidate = pick(owner, pool, others, in_engine + [[nil, excluding]])
    candidate.present? && candidate.address != excluding
  end

  # Sessão nova sem IP (#1516, M6): fica pendente, parada (WhatsappProxy::Hold, #3451), e a reconciliação dá o IP quando
  # houver. Só com o recurso ligado e caixa conhecida; atribuição existente não muda. O alerta é urgente, porque a caixa não
  # liga até ganhar o IP. Com o plano esgotado, `for` já avisou (`plano_esgotado`, urgente): não repete. `alert: false`: a
  # sessão reaproveitada já tem proxy no motor e está ligada; só fica pendente para a reconciliação dar um IP gerenciado.
  def mark_pending!(session_name, alert: true)
    return unless enabled?

    owner = WhatsappProxy::SessionOwner.find(session_name)
    return if owner.nil? || WhatsappProxy::Assignment.exists?(session_name: session_name)

    WhatsappProxy::Assignment.create!(session_name: session_name, account_id: owner.account_id, pool: owner.pool,
                                      assigned_at: Time.current)
    return if !alert || exhausted?(session_name)

    WhatsappProxy::Alert.notify!('caixa_sem_proxy', "session=#{session_name} parada esperando IP: nova tentativa na reconciliação",
                                 level: :error, session: session_name, pool: owner.pool)
  end

  # A sessão saiu do motor: o número deixa o IP (que volta ao plano quando não sobra número da conta nele).
  def release!(session_name)
    WhatsappProxy::Assignment.where(session_name: session_name).delete_all
  end

  # A lista do motor já lida nesta rodada (a reconciliação passa a dela): uma chamada por rodada, não por atribuição.
  def use_engine_sessions(sessions)
    @engine_list = sessions
  end

  private

  def settle(session_name, owner, pool, in_engine)
    WhatsappProxy::Assignment.exclusively do
      assignment = WhatsappProxy::Assignment.find_by(session_name: session_name)
      next if assignment&.external?

      kept(assignment, owner) || reassign(session_name, owner, assignment, pool, in_engine)
    end
  end

  # Recurso desligado: nil calado (comportamento de antes). Ligado sem chave: nil com aviso.
  def ready?(session_name)
    return false unless self.class.feature_enabled?
    return true if pool('isp').configured?

    warn_nil('WEBSHARE_API_KEY ausente', session_name)
    false
  end

  # Fica onde está quando o IP ainda serve e o plano/conta batem — ou quando não batem, mas o número é importado e a
  # migração automática está desligada (aí vale o plano em que ele já está).
  def kept(assignment, owner)
    return if assignment.nil? || assignment.migratable_to?(owner)

    self.class.listed(pool(assignment.pool), assignment)
  end

  def reassign(session_name, owner, assignment, pool, in_engine)
    return if in_engine.nil?

    others = WhatsappProxy::Assignment.where.not(session_name: session_name)
    candidate = pick(owner, pool, others, in_engine)
    return pool_exhausted!(session_name, pool) if candidate.nil?
    return Untested.new(candidate) unless probe(pool).known?(candidate)

    log_reassign(session_name, assignment, candidate, pool)
    record = assignment || WhatsappProxy::Assignment.new(session_name: session_name)
    # O estado atual fica guardado (previous_*) até o motor confirmar a troca.
    record.update!(record.previous_attributes.merge(
                     account_id: owner.account_id, pool: pool.name, origin: 'assigned', webshare_proxy_id: candidate.id,
                     proxy_address: candidate.address, proxy_port: candidate.port, assigned_at: Time.current, credential_digest: nil
                   ))
    candidate
  end

  # [nome, host] das outras sessões do motor que têm proxy. Só o host: a credencial que o motor devolve é descartada.
  # Motor fora: nil, e nada é atribuído de novo (sem a lista não dá para garantir IP livre).
  def engine_sessions(session_name)
    @engine_list ||= Array(@engine.list_sessions(all: true))
    @engine_list.filter_map do |session|
      next if session['name'] == session_name

      host = WhatsappProxy::Server.host(session.dig('config', 'proxy', 'server'))
      [session['name'], host] if host
    end
  rescue Waha::Client::Error => e
    warn_nil("motor não listou as sessões (#{e.class})", session_name)
  end

  def log_reassign(session_name, assignment, candidate, pool)
    if assignment
      Rails.logger.warn("[whatsapp_proxy] session=#{session_name} sai de #{assignment.server} (#{assignment.pool}) " \
                        "para #{candidate.server} (#{pool.name})")
    else
      Rails.logger.info("[whatsapp_proxy] session=#{session_name} recebe #{candidate.server} (#{pool.name})")
    end
  end

  def exhausted
    @exhausted ||= Set.new
  end

  def unanswered
    @unanswered ||= Set.new
  end

  def no_answer!(session_name, pool)
    unanswered << session_name
    Rails.logger.warn("[whatsapp_proxy] plano #{pool.name}: nenhum IP livre testado respondeu: session=#{session_name} espera IP")
    nil
  end

  # Fatia vazia já alertou `fatia_vazia`: não é "plano esgotado". O alerta fica com quem chamou: a reconciliação junta
  # todos os números da rodada num só (`sem_ip_para_trocar`); a caixa nova avisa em `for`.
  def pool_exhausted!(session_name, pool)
    return if pool.slice.empty?

    exhausted << session_name
    Rails.logger.warn("[whatsapp_proxy] plano #{pool.name} sem IP do Brasil livre na fatia desta stack: session=#{session_name} espera IP")
    nil
  end

  def warn_exhausted(session_name, owner)
    return unless exhausted?(session_name)

    WhatsappProxy::Alert.notify!('plano_esgotado', "plano #{owner.pool} sem IP do Brasil livre na fatia desta stack: " \
                                                   "session=#{session_name} espera IP. Ponha IPs na fatia ou compre mais.",
                                 level: :error, session: session_name, pool: owner.pool)
  end

  def warn_nil(reason, session_name)
    Rails.logger.warn("[whatsapp_proxy] #{reason}: session=#{session_name} segue sem proxy")
    nil
  end
end
