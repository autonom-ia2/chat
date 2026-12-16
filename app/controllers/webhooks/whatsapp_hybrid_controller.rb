# Webhook do motor WAHA para a sessão auxiliar do WhatsApp Híbrido (chat#1067).
# Só recebe estado da sessão e confirmação de entrega. Autentica pelo HMAC sha512 do corpo cru com o
# segredo da conexão (comparação em tempo constante). Endereço desconhecido e assinatura inválida
# recebem a mesma resposta, e nada do corpo é usado antes de a assinatura conferir.
# Contra reenvio (#1094): o `id` e o `timestamp` vêm dentro do corpo assinado. Evento fora da janela
# de 5 minutos é recusado; evento já visto (mesmo id) é aceito sem efeito.
class Webhooks::WhatsappHybridController < ActionController::API
  # Eventos de estado e de confirmação têm poucos KB; acima disto não é o motor.
  MAX_BODY_BYTES = 64.kilobytes
  MAX_CLOCK_SKEW_MS = 5.minutes.in_milliseconds
  SEEN_EVENT_TTL = 10.minutes.to_i
  CAPPING_FIELDS = %w[cappingStatus totalQuota usedQuota cycleStart cycleEnd].freeze
  TIMELOCK_FIELDS = %w[enforcementType isActive timeEnforcementEnds].freeze

  before_action :reject_oversized_body
  before_action :authenticate_engine

  def create
    body = JSON.parse(request.raw_post)
    return head :bad_request unless body.is_a?(Hash) && fresh?(body)

    event = body['event'].to_s
    return head :ok unless WhatsappHybrid::SessionManager::WEBHOOK_EVENTS.include?(event)
    return head :ok unless first_delivery?(body['id'])

    WhatsappHybrid::WebhookEventJob.perform_later(@connection.id, event, used_fields(body))
    head :ok
  rescue JSON::ParserError
    head :bad_request
  end

  private

  def reject_oversized_body
    head :payload_too_large if request.content_length.to_i > MAX_BODY_BYTES || request.raw_post.bytesize > MAX_BODY_BYTES
  end

  def authenticate_engine
    @connection = WhatsappHybrid::Connection.find_by(public_id: request.path_parameters[:public_id].to_s)
    head :unauthorized unless @connection && valid_signature?
  end

  def valid_signature?
    received = request.headers['X-Webhook-Hmac'].to_s.downcase
    return false if received.blank? || @connection.webhook_secret.blank?

    expected = OpenSSL::HMAC.hexdigest('SHA512', @connection.webhook_secret, request.raw_post)
    ActiveSupport::SecurityUtils.secure_compare(expected, received)
  end

  # O instante vem do corpo assinado (ms); o cabeçalho X-Webhook-Timestamp não é assinado.
  def fresh?(body)
    sent_at = body['timestamp']
    sent_at.is_a?(Numeric) && ((Time.current.to_f * 1000) - sent_at).abs <= MAX_CLOCK_SKEW_MS
  end

  def first_delivery?(event_id)
    return false if event_id.blank?

    ::Redis::Alfred.set("whatsapp_hybrid:evt:#{@connection.id}:#{event_id}", 1, nx: true, ex: SEEN_EVENT_TTL)
  end

  # Só o que o job usa: nada de dado pessoal sobrando na fila. `me` (o número conectado) vem no topo do evento.
  # `from_me` e `aparelho` (#2246): o ack de mensagem RECEBIDA lida no celular; do `_data.Sender` vai só o número do
  # aparelho que leu e, do `id`, só o id físico (o chat é o telefone do cliente), nunca o telefone.
  def used_fields(body)
    payload = body['payload'].is_a?(Hash) ? body['payload'] : {}
    me = body['me'].is_a?(Hash) ? body['me'].slice('id') : nil
    capping = payload.dig('data', 'messageCapping')
    capping = capping.slice(*CAPPING_FIELDS) if capping.is_a?(Hash)
    { 'status' => payload['status'], 'ack' => payload['ack'], 'id' => ack_id(payload), 'me' => me, 'capping' => capping,
      'timelock' => reachout_timelock(body), 'from_me' => payload['fromMe'], 'aparelho' => reading_device(payload),
      'login_perdido' => login_perdido(payload) }.compact
  end

  # Só o fato, nunca o motivo do motor (#3923). Ele vem em `payload.data.reason` ou em `payload.reason`.
  def login_perdido(payload)
    data = payload['data']
    reason = (data['reason'] if data.is_a?(Hash)) || payload['reason']
    true if Waha::Conexoes::MotivoDaQueda.login_perdido?(reason)
  end

  def ack_id(payload)
    payload['fromMe'] == false ? WhatsappHybrid::LeituraNoCelular.id_fisico(payload['id']) : payload['id']
  end

  def reading_device(payload)
    data = payload['_data']
    WhatsappHybrid::LeituraNoCelular.aparelho(data['Sender']) if data.is_a?(Hash)
  end

  # Limite de conversas novas que o motor manda em `me.reachoutTimelock` (chat#1486).
  def reachout_timelock(body)
    timelock = body['me'].is_a?(Hash) ? body['me']['reachoutTimelock'] : nil
    timelock.slice(*TIMELOCK_FIELDS) if timelock.is_a?(Hash)
  end
end
