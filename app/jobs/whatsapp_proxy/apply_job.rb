# Aplica no motor o proxy atribuído a uma sessão (#1516), agendado pela reconciliação ou pela atualização da aba do
# Híbrido. Recebe só o nome da sessão: a credencial vem de novo da API aqui dentro, para nunca passar pela fila (Redis).
# - Um por sessão de cada vez (WhatsappProxy::SessionLock: token único, compare-and-delete; a rake de migrar usa a
#   mesma trava).
# - Atribuição em recuo (troca desfeita há pouco): sai sem fazer nada — inclusive um job repetido que já estava na fila.
# - Atribuição pendente com a sessão parada (caixa esperando IP, #3451): grava o proxy e liga a sessão.
# - Antes do PUT confere o motor: proxy (host:porta) e credencial já iguais → só registra, sem PUT e sem zerar o recuo.
# - Número que voltou sozinho no IP que tinha falhado no teste (#4278) enquanto a troca esperava na fila: fica nele, sem PUT. O motivo
#   da troca vem no próprio job (DEAD_IP): com vários números no mesmo IP, o primeiro que volta já tira o IP da quarentena, e os
#   outros não podem depender dela.
# - Troca desfeita: a atribuição volta inteira ao estado anterior (ou pendente) e entra em recuo (10 min a 24 h);
#   alerta `troca_desfeita` na primeira falha e no recuo máximo. Volta que falhou (alerta `volta_falhou` já saiu): o
#   motor é relido e a tabela fica igual ao que ele mostra; ilegível, fica sem credencial para a convergência resolver.
class WhatsappProxy::ApplyJob < ApplicationJob
  queue_as :low

  DEAD_IP = 'dead_ip'.freeze

  # motivo: DEAD_IP quando o IP não respondeu ao motor; nil nas outras trocas.
  def perform(session_name, motivo = nil)
    WhatsappProxy::SessionLock.with(session_name) { apply(session_name, motivo) }
  end

  private

  def apply(session_name, motivo)
    assignment = WhatsappProxy::Assignment.find_by(session_name: session_name)
    return if assignment&.in_backoff?

    held = held?(assignment)

    assigner = WhatsappProxy::Assigner.new(pace: WhatsappProxy::Probe::JOB)
    proxy = assigner.for(session_name)
    return if proxy.nil?

    remote = client.get_session(session_name, timeout: WhatsappProxy::SessionUpdater::READ_TIMEOUT)
    return if came_back?(session_name, remote, motivo)

    change(assigner, session_name, proxy, remote, held: held)
  rescue Waha::Client::NotFound
    Rails.logger.warn("[whatsapp_proxy] session=#{session_name} não existe no motor: atribuição liberada")
    assigner&.release!(session_name)
  rescue Waha::Client::Error => e
    Rails.logger.warn("[whatsapp_proxy] troca de proxy falhou session=#{session_name}: #{e.class}")
    record_failure(session_name, &:apply_failed!)
  end

  def client
    @client ||= Waha::Client.new
  end

  # Caixa esperando IP (WhatsappProxy::Hold, #3451), inclusive com o IP que a reconciliação acabou de dar: com o proxy gravado
  # no motor, a sessão parada liga, mesmo que o motor já tivesse o proxy (tentativa anterior que gravou e não ligou). Híbrido
  # pausado fica parado.
  def held?(assignment)
    assignment.present? && WhatsappProxy::Hold.waiting?(assignment) && !WhatsappProxy::Hold.paused?(assignment.session_name)
  end

  def change(assigner, session_name, proxy, remote, held:)
    return assigner.mark_confirmed!(session_name, proxy) if nothing_to_do?(held, remote, proxy)

    remember_engine_state(assigner, session_name, remote)
    outcome = WhatsappProxy::SessionUpdater.new(client: client).apply!(session_name, proxy, before: remote, start_stopped: held)
    record_outcome(assigner, session_name, proxy, outcome)
  end

  # Número conectado não é mexido: o IP que parecia morto voltou a servir, e sai da quarentena. Sem o motivo no job (troca agendada
  # de novo por outra razão), vale a quarentena por falta de resposta.
  def came_back?(session_name, remote, motivo)
    return false unless remote['status'] == WhatsappProxy::SessionUpdater::WORKING

    WhatsappProxy::Assignment.exclusively do
      assignment = WhatsappProxy::Assignment.find_by(session_name: session_name)
      address = previous_ip_in_use(assignment, remote)
      next false if address.nil?

      no_answer = WhatsappProxy::Quarantine.no_answer?(address)
      next false unless no_answer || motivo == DEAD_IP

      assignment.stay_on_previous!
      WhatsappProxy::Quarantine.release!(address) if no_answer
      Rails.logger.info("[whatsapp_proxy] session=#{session_name} voltou sozinha em #{assignment.server}: troca cancelada")
      true
    end
  rescue ActiveRecord::RecordInvalid
    false
  end

  # O IP de antes da troca, se é nele que o motor ainda está.
  def previous_ip_in_use(assignment, remote)
    server, = WhatsappProxy::EngineProxy.from_session(remote)
    address = assignment&.previous_proxy_address
    address if address.present? && WhatsappProxy::Server.host(server) == address
  end

  def record_outcome(assigner, session_name, proxy, outcome)
    case outcome
    when :applied
      assigner.mark_applied!(session_name, proxy)
      Rails.logger.info("[whatsapp_proxy] session=#{session_name} agora sai por #{proxy.server}")
    when :rolled_back then failed!(session_name, proxy)
    when :rollback_failed
      server, digest = WhatsappProxy::EngineProxy.read(client, session_name)
      record_failure(session_name) { |assignment| assignment.rollback_failed!(engine_server: server, engine_digest: digest) }
    when :failed then record_failure(session_name, &:apply_failed!)
    when :not_started then record_failure(session_name, &:revert_failed_apply!)
    when :refused then WhatsappProxy::Assignment.where(session_name: session_name).update_all(apply_scheduled_at: nil) # rubocop:disable Rails/SkipsModelValidations
    end
  end

  # O IP que o motor usa agora vira o estado guardado antes do PUT (troca que manteve o IP da tabela, ex. :drift), para
  # a volta voltar a ele — só se for um IP conhecido da lista do plano.
  def remember_engine_state(assigner, session_name, remote)
    assignment = WhatsappProxy::Assignment.find_by(session_name: session_name)
    server, = WhatsappProxy::EngineProxy.from_session(remote)
    return if assignment.nil? || server.nil?

    listed = assigner.pool(assignment.pool).proxies.find { |proxy| WhatsappProxy::Server.same?(proxy.server, server) }
    assignment.remember_engine_state!(listed)
  end

  # O motor voltou à configuração anterior: a atribuição volta junto e entra em recuo.
  def failed!(session_name, proxy)
    assignment = record_failure(session_name, &:revert_failed_apply!)
    return if assignment.nil?
    return unless assignment.apply_failures == 1 || assignment.backoff_exhausted?

    WhatsappProxy::Alert.notify!('troca_desfeita', "troca de proxy da session=#{session_name} para #{proxy.server} desfeita " \
                                                   "(falha #{assignment.apply_failures}); nova tentativa com recuo",
                                 level: :error, session: session_name, ip: proxy.server, count: assignment.apply_failures)
  end

  # Volta que bate em outra conta ou no limite do IP (raro: alguém pegou o IP antigo): fica pendente, sem estado anterior.
  def record_failure(session_name)
    WhatsappProxy::Assignment.exclusively do
      assignment = WhatsappProxy::Assignment.find_by(session_name: session_name)
      next if assignment.nil?

      yield assignment
      assignment
    rescue ActiveRecord::RecordInvalid
      assignment.reload.update!(WhatsappProxy::Assignment::FORGET_PREVIOUS.merge(
                                  proxy_address: nil, proxy_port: nil, webshare_proxy_id: nil, credential_digest: nil,
                                  apply_failures: assignment.apply_failures + 1, last_apply_failed_at: Time.current
                                ))
      assignment
    end
  end

  # A caixa esperando IP ainda precisa ligar, mesmo com o proxy já no motor.
  def nothing_to_do?(held, remote, proxy)
    !held && already_applied?(remote, proxy)
  end

  def already_applied?(remote, proxy)
    server, digest = WhatsappProxy::EngineProxy.from_session(remote)
    WhatsappProxy::Server.same?(server, proxy.server) && digest == proxy.credential_digest
  end
end
