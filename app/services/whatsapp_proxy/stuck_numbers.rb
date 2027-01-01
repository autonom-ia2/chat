# Número preso fora do ar (#4278): com login, STARTING ou FAILED há uns 20 minutos, sem bloqueio do WhatsApp. O teste do IP dele,
# feito pelo motor (WhatsappProxy::Probe), separa as duas causas:
# - não responde: :dead. Troca de IP, urgente, mesmo em falha geral e mesmo que já tenha trocado hoje;
# - responde: :answers. O IP não é a causa, e trocar não ajuda. Reinicia a sessão uma vez (WhatsappProxy::RestartJob) e, se ela não
#   voltar, avisa uma vez. Um reinício e um aviso por queda, e não por dia: a caixa que a pessoa deixou desligada pode passar meses em
#   FAILED. Em falha geral não reinicia: seriam dezenas de sessões ao mesmo tempo, com o motor já em apuros;
# - não sei: nil. Nada muda.
# Parado (STOPPED), pedindo QR, sem login, bloqueado, pausado, em recuo ou com troca em andamento nunca entra aqui. Redis fora: não se sabe
# há quanto tempo está fora, e ninguém é tocado.
class WhatsappProxy::StuckNumbers
  OFF = WhatsappProxy::Health::UNSTABLE_STATUSES
  # A queda é vista até 10 minutos depois de acontecer, e a rodada é de 10 em 10. Um minuto menos que duas rodadas, para o
  # atraso da fila não empurrar a troca para a seguinte: a prova sai na terceira rodada, de 20 a 30 minutos depois da queda.
  AFTER = 19.minutes
  # Tempo para a sessão reiniciada voltar (a fila espaça os reinícios em até 10 minutos).
  RESTART_GRACE = 15.minutes

  # Bloqueado pelo WhatsApp, com o bloqueio ainda valendo, ou sem login no celular: nem o IP nem o reinício resolvem. Híbrido pausado:
  # só o "Retomar" liga.
  def self.leave_alone?(session_name, inbox_id)
    return true if Waha::Conexoes::EstadoDaSessao.sem_login?(inbox_id) || WhatsappProxy::Hold.paused?(session_name)

    conexao = Waha::Conexao.abertas.find_by(inbox_id: inbox_id)
    conexao&.motivo == Waha::Conexoes::MotivoDaQueda::BLOQUEADO && (conexao.motivo_ate.nil? || conexao.motivo_ate.future?)
  end

  # sessions: as sessões do motor desta rodada, por nome.
  def initialize(assigner:, outage:, sessions:)
    @assigner = assigner
    @outage = outage
    @sessions = sessions
    @stuck = Set.new
  end

  # Começo da rodada: marca desde quando cada um está fora (também em falha geral) e testa os IPs dos presos de uma vez.
  def test!(assignments)
    assignments.each { |assignment| WhatsappProxy::Health.track_off!(assignment.session_name, status_of(assignment)) }
    stuck = assignments.select { |assignment| stuck?(assignment) }
    @stuck.merge(stuck.map(&:session_name))
    stuck.group_by(&:pool).each { |name, list| test_pool(@assigner.pool(name), list) }
  end

  # :dead, :answers ou nil (não está preso, ou não sei).
  def verdict(assignment)
    return unless @stuck.include?(assignment.session_name)

    pool = @assigner.pool(assignment.pool)
    proxy = current_ip(pool, assignment)
    return if proxy.nil?
    return :dead if @assigner.probe(pool).dead?(proxy)

    :answers if @assigner.probe(pool).answers?(proxy)
  end

  # [:restart, false] enquanto o reinício desta queda não saiu; depois disso, só o aviso.
  def restart(assignment)
    name = assignment.session_name
    return if @outage.general?(assignment.pool) || @outage.just_ended?(name)

    restarted_at = WhatsappProxy::Health.restarted_at(name)
    return [:restart, false] if restarted_at.nil?

    warn_not_back(name, restarted_at) if restarted_at <= RESTART_GRACE.ago
    nil
  end

  private

  def status_of(assignment)
    @sessions.dig(assignment.session_name, 'status').to_s
  end

  def stuck?(assignment)
    return false unless OFF.include?(status_of(assignment))
    return false if assignment.pending? || assignment.in_backoff? || assignment.in_flight?
    return false unless WhatsappProxy::Health.off_for?(assignment.session_name, AFTER)

    owner = WhatsappProxy::SessionOwner.find(assignment.session_name)
    owner.present? && !self.class.leave_alone?(assignment.session_name, owner.inbox_id)
  end

  # Erro da Webshare aqui é o mesmo que a decisão de cada número vai encontrar: quem conta e avisa é a reconciliação.
  def test_pool(pool, assignments)
    @assigner.probe(pool).test!(assignments.filter_map { |assignment| current_ip(pool, assignment) })
  rescue Webshare::Client::Error
    nil
  end

  # Da lista inteira do plano: o IP em quarentena também é testado.
  def current_ip(pool, assignment)
    pool.proxies.find { |proxy| proxy.address == assignment.proxy_address && proxy.port == assignment.proxy_port }
  end

  # Só se o reinício foi nesta queda: o de antes de a sessão ser parada ou pedir QR não diz nada sobre ela.
  def warn_not_back(name, restarted_at)
    since = WhatsappProxy::Health.off_since(name)
    return if since.nil? || restarted_at < since
    return unless WhatsappProxy::Health.claim_not_back_alert!(name)

    minutes = ((Time.current - since) / 60).to_i
    WhatsappProxy::Alert.notify!('numero_nao_voltou', "session=#{name} fora há #{minutes} min: o IP responde e reiniciar não resolveu",
                                 level: :error, session: name, subject: "#{name}:#{since.to_i}", minutes: minutes)
  end
end
