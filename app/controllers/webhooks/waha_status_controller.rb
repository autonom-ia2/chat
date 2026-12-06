# #3419 — o webhook global de estado do motor WAHA (WHATSAPP_HOOK_URL com WHATSAPP_HOOK_EVENTS=session.status), para as caixas WAHA
# comuns. É por ele que chega o motivo da queda, que o GET da sessão não traz. Global: vale para todas as sessões do motor sem mexer
# na configuração de nenhuma (mudar a configuração reinicia a sessão).
#
# Mesmo cuidado do Webhooks::WhatsappHybridController: HMAC sha512 do corpo cru com o segredo do painel
# (WAHA_STATUS_WEBHOOK_HMAC_KEY, o mesmo WHATSAPP_HOOK_HMAC_KEY do motor), comparação em tempo constante, janela de 5 minutos pelo
# `timestamp` do corpo assinado e evento repetido aceito sem efeito. Sem o segredo configurado, recusa tudo.
class Webhooks::WahaStatusController < ActionController::API
  MAX_BODY_BYTES = 64.kilobytes
  MAX_CLOCK_SKEW_MS = 5.minutes.in_milliseconds
  SEEN_EVENT_TTL = 10.minutes.to_i
  EVENTO = 'session.status'.freeze
  # Só o que Waha::Conexoes::MotivoDaQueda lê: nada de JID nem de texto do motor na fila.
  CAMPOS_DO_MOTIVO = %w[event code expireSeconds reason Code Expire Reason].freeze

  before_action :reject_oversized_body
  before_action :authenticate_engine

  def create
    body = JSON.parse(request.raw_post)
    return head :bad_request unless body.is_a?(Hash) && fresh?(body)

    enfileirar(body) if body['event'] == EVENTO && body['session'].is_a?(String) && first_delivery?(body['id'])
    head :ok
  rescue JSON::ParserError
    head :bad_request
  end

  private

  def reject_oversized_body
    head :payload_too_large if request.content_length.to_i > MAX_BODY_BYTES || request.raw_post.bytesize > MAX_BODY_BYTES
  end

  def authenticate_engine
    head :unauthorized unless secret && valid_signature?
  end

  def secret
    ENV.fetch('WAHA_STATUS_WEBHOOK_HMAC_KEY', '').presence
  end

  def valid_signature?
    received = request.headers['X-Webhook-Hmac'].to_s.downcase
    return false if received.blank?

    ActiveSupport::SecurityUtils.secure_compare(OpenSSL::HMAC.hexdigest('SHA512', secret, request.raw_post), received)
  end

  # O instante vem do corpo assinado (ms); o cabeçalho X-Webhook-Timestamp não é assinado.
  def fresh?(body)
    sent_at = body['timestamp']
    sent_at.is_a?(Numeric) && ((Time.current.to_f * 1000) - sent_at).abs <= MAX_CLOCK_SKEW_MS
  end

  def first_delivery?(event_id)
    return false if event_id.blank?

    ::Redis::Alfred.set("waha_status:evt:#{event_id}", 1, nx: true, ex: SEEN_EVENT_TTL)
  end

  def enfileirar(body)
    payload = body['payload'].is_a?(Hash) ? body['payload'] : {}
    Waha::Conexoes::EstadoDaSessaoJob.perform_later(body['session'], payload['status'].to_s, motivo(payload), Time.current.to_i)
  end

  # O motor põe o motivo em `payload.data.reason` (setStatus com dados); `payload.reason` também é lido.
  def motivo(payload)
    data = payload['data']
    reason = (data['reason'] if data.is_a?(Hash)) || payload['reason']
    reason.slice(*CAMPOS_DO_MOTIVO) if reason.is_a?(Hash)
  end
end
