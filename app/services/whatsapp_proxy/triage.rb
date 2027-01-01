# Decide, numa rodada da reconciliação, o que fazer com cada atribuição (#1516). Devolve [motivo, urgente?] ou nil.
# Regras (caminhos tristes revisados):
# - sessão que o motor não tem, parada (STOPPED, desligada de propósito) ou pedindo QR (aparelho desvinculado) nunca é
#   tocada; a de QR entra no resumo diário;
# - em recuo de troca desfeita, espera (fora da conta das vagas da rodada);
# - pendente (nasceu sem proxy): :pending, só com a sessão WORKING. Parada e esperando IP (WhatsappProxy::Hold, #3451):
#   :pending urgente, ganha o IP e liga (menos o Híbrido pausado);
# - convergência com o motor (WhatsappProxy::Convergence): o motor é a fonte da verdade — a tabela se ajusta a ele ou
#   a troca é agendada (:drift);
# - plano/conta errados (número que trocou de tipo) e credencial trocada: só com a sessão WORKING;
# - IP que sumiu da lista: urgente se a sessão também está fora de WORKING; se está WORKING, só depois de duas leituras
#   seguidas (GONE_CONFIRM) e sem urgência;
# - preso fora do ar há uns 20 min com o IP sem resposta ao motor (WhatsappProxy::StuckNumbers, #4278): :dead_ip, urgente, também em
#   falha geral; com o IP respondendo: :restart, uma vez por queda, sem trocar de IP;
# - número irmão num IP em quarentena: troca se ele próprio está fora; WORKING, troca sem urgência (a rodada limita). Em
#   quarentena por não responder: fora há pouco, :dead_ip sem urgência; WORKING, o IP voltou, fica;
# - instável (WhatsappProxy::Health, só quem caiu de WORKING; nunca em falha geral; nunca sem a rodada anterior);
# - celular desconectado (#3923): o motor mostra FAILED, igual a IP ruim, e só pede QR depois de reiniciar. Com a caixa sem login
#   (Waha::Conexoes::EstadoDaSessao), a queda não conta como instável: entra no resumo do dia, como a de QR.
class WhatsappProxy::Triage
  OFF = WhatsappProxy::Health::UNSTABLE_STATUSES
  GONE_CONFIRM_TTL = 30.minutes.to_i

  # sessions: as sessões do motor desta rodada, por nome (com status e config).
  def initialize(assigner:, outage:, sessions:)
    @assigner = assigner
    @outage = outage
    @sessions = sessions
    @convergence = WhatsappProxy::Convergence.new(assigner, sessions)
    @stuck = WhatsappProxy::StuckNumbers.new(assigner: assigner, outage: outage, sessions: sessions)
  end

  # Antes da primeira decisão da rodada: os testes de IP saem todos juntos.
  def start!(assignments)
    @stuck.test!(assignments)
  end

  def call(assignment)
    session = @sessions[assignment.session_name]
    return if session.nil?

    status = session['status'].to_s
    return held(assignment) if status == 'STOPPED' && WhatsappProxy::Hold.waiting?(assignment)
    return if untouchable?(assignment, status)

    touchable(assignment, session, status)
  end

  private

  def touchable(assignment, session, status)
    health = health_of(assignment, status)
    return if assignment.in_backoff? || assignment.in_flight?
    return (status == 'WORKING' ? [:pending, false] : nil) if assignment.pending?

    decide(assignment, session, status, health)
  end

  def held(assignment)
    return if assignment.in_backoff? || assignment.in_flight? || WhatsappProxy::Hold.paused?(assignment.session_name)

    [:pending, true]
  end

  # Parada (desligada de propósito) ou pedindo QR (aparelho desvinculado): nunca tocada; QR entra no resumo do dia.
  def untouchable?(assignment, status)
    case status
    when 'STOPPED' then WhatsappProxy::Health.clear_off!(assignment.session_name)
    when 'SCAN_QR_CODE' then WhatsappProxy::Health.unlinked!(assignment.session_name)
    else return false
    end
    true
  end

  def decide(assignment, session, status, health)
    owner = WhatsappProxy::SessionOwner.find(assignment.session_name)
    drift = @convergence.call(assignment, session, status, owner)
    return drift if drift
    return wrong_plan(assignment, status) if assignment.migratable_to?(owner)

    stuck_or_ip_change(assignment, status) { ([:unstable, false] if health == :unstable) || credential_change(assignment, session, status) }
  end

  # Fora do ar, o número no plano errado só é movido se o IP dele não responde (#4278).
  def wrong_plan(assignment, status)
    return [:plan, false] if status == 'WORKING'

    [:dead_ip, true] if @stuck.verdict(assignment) == :dead
  end

  # IP sumido vem antes: não há o que testar nele. Preso com o IP respondendo não troca por instabilidade.
  def stuck_or_ip_change(assignment, status)
    change = ip_change(assignment, status)
    return change if change&.first == :gone

    verdict = @stuck.verdict(assignment)
    return [:dead_ip, true] if verdict == :dead
    return change if change

    verdict == :answers ? @stuck.restart(assignment) : yield
  end

  def health_of(assignment, status)
    if @outage.general?(assignment.pool) || @outage.just_ended?(assignment.session_name)
      WhatsappProxy::Health.reset!(assignment.session_name)
      return
    end
    return WhatsappProxy::Health.unlinked!(assignment.session_name) if sem_login?(assignment, status)

    health = WhatsappProxy::Health.observe!(assignment.session_name, status,
                                            previous: @outage.previous_status(assignment.session_name))
    warn_long_off(assignment)
    health if @outage.known?
  end

  # WORKING apaga a marca, para o evento de volta que se perdeu não esconder a próxima queda por IP.
  def sem_login?(assignment, status)
    inbox_id = WhatsappProxy::SessionOwner.find(assignment.session_name)&.inbox_id
    return false if inbox_id.nil?

    Waha::Conexoes::EstadoDaSessao.com_login!(inbox_id) if status == 'WORKING'
    OFF.include?(status) && Waha::Conexoes::EstadoDaSessao.sem_login?(inbox_id)
  rescue Redis::BaseError
    false
  end

  # Fora de WORKING há mais de 24 h (e sem virar "instável": não caiu de WORKING): só avisa, uma vez por dia.
  def warn_long_off(assignment)
    return unless WhatsappProxy::Health.off_for_long?(assignment.session_name)

    WhatsappProxy::Alert.notify!('sessao_fora_24h', "session=#{assignment.session_name} fora de WORKING há mais de 24 h",
                                 session: assignment.session_name, subject: "#{assignment.session_name}:#{Date.current}",
                                 window: 1.day)
  end

  def ip_change(assignment, status)
    pool = @assigner.pool(assignment.pool)
    return gone(assignment, status) unless pool.serving_ignoring_quarantine?(assignment.proxy_address, assignment.proxy_port)

    forget_gone(assignment)
    return unless pool.quarantined?(assignment.proxy_address)

    no_answer = WhatsappProxy::Quarantine.no_answer?(assignment.proxy_address)
    return [no_answer ? :dead_ip : :quarantined, false] if OFF.include?(status)

    [:quarantined_working, false] unless no_answer
  end

  # IP sumido: sessão fora troca já; sessão WORKING espera confirmar na rodada seguinte (lista instável da Webshare).
  def gone(assignment, status)
    return [:gone, true] if OFF.include?(status)
    return [:gone, false] if gone_seen_before?(assignment)

    nil
  end

  def gone_seen_before?(assignment)
    !::Redis::Alfred.set(gone_key(assignment), '1', nx: true, ex: GONE_CONFIRM_TTL)
  rescue Redis::BaseError
    false
  end

  def forget_gone(assignment)
    ::Redis::Alfred.delete(gone_key(assignment))
  rescue Redis::BaseError
    nil
  end

  def gone_key(assignment)
    "whatsapp_proxy:gone_seen:#{assignment.session_name}"
  end

  # Credencial mascarada pelo motor: não dá para comparar, não reaplica.
  def credential_change(assignment, session, status)
    return unless status == 'WORKING' && !WhatsappProxy::EngineProxy.masked?(session)

    listed = WhatsappProxy::Assigner.listed(@assigner.pool(assignment.pool), assignment)
    [:credential, false] if listed && listed.credential_digest != assignment.credential_digest
  end
end
