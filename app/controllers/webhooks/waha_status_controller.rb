# #3419 — o webhook global de estado do motor WAHA (WHATSAPP_HOOK_URL com WHATSAPP_HOOK_EVENTS=session.status), para as caixas WAHA
# comuns. É por ele que chega o motivo da queda, que o GET da sessão não traz. Global: vale para todas as sessões do motor sem mexer
# na configuração de nenhuma (mudar a configuração reinicia a sessão).
#
# Mesmo cuidado do Webhooks::WhatsappHybridController: HMAC sha512 do corpo cru com o segredo do painel
# (WAHA_STATUS_WEBHOOK_HMAC_KEY, o mesmo WHATSAPP_HOOK_HMAC_KEY do motor), comparação em tempo constante, janela de 5 minutos pelo
# `timestamp` do corpo assinado e evento repetido aceito sem efeito. Sem o segredo configurado, recusa tudo (401, sem corpo).
#
# O motor manda o estado de TODAS as sessões dele, inclusive as que não são caixa WAHA comum do painel: a do WhatsApp Híbrido (que tem
# o webhook próprio, Webhooks::WhatsappHybridController) e a de outro sistema no mesmo motor. Essas são descartadas aqui, sem gravar,
# sem fila e sem log com o nome da sessão (que é o número): só um contador por dia. O corpo nem vira params do Rails, que iria para o
# log da requisição (Middleware::WahaStatusBodyGuard).
# Exceção (#3748): a ligação da sessão do Híbrido. Em coexistência a API oficial não tem Calling, e a ligação da caixa oficial
# passa pela sessão auxiliar dela: `call.status` e `call.recording` dessa sessão seguem o caminho das ligações
# (Waha::Ligacoes::Caixa.da_sessao). O estado dela continua com o webhook próprio.
class Webhooks::WahaStatusController < ActionController::API
  MAX_BODY_BYTES = 64.kilobytes
  MAX_CLOCK_SKEW_MS = 5.minutes.in_milliseconds
  SEEN_EVENT_TTL = 10.minutes.to_i
  EVENTO = 'session.status'.freeze
  # #3502: o estado de cada ligação de voz atendida pelo motor (c2y-calls-1). Só com o motor das ligações
  # (WHATSAPP_HOOK_EVENTS=session.status,call.status,call.recording) e só no Enterprise, que tem o registro de ligação.
  EVENTO_DA_LIGACAO = 'call.status'.freeze
  # Espera e passagem (#3512): onHold, heldAt, audioAttached (o socket principal), sideAttached, handoverAt e music.
  # #3508: `recording`, o estado da gravação. #3890: `listeners`, quem está ouvindo a ligação (Waha::Ligacoes::Ouvintes).
  CAMPOS_DA_LIGACAO = %w[id from direction isVideo isGroup status reason durationSeconds startedAt answeredAt endedAt recording
                         onHold heldAt audioAttached sideAttached handoverAt music listeners].freeze
  # #3508: a gravação de uma ligação está pronta no motor (ou não deu para gravar). Sem o `from`: o painel não precisa do
  # número para buscar o arquivo, e o job não o carrega.
  EVENTO_DA_GRAVACAO = 'call.recording'.freeze
  CAMPOS_DA_GRAVACAO = %w[id status partial reason sha256 bytes durationSeconds overdue health].freeze
  # Só o que Waha::Conexoes::MotivoDaQueda lê: nada de JID nem de texto do motor na fila.
  CAMPOS_DO_MOTIVO = %w[event code expireSeconds reason Code Expire Reason].freeze
  SESSOES_ALHEIAS = 'waha_status:sessoes_alheias'.freeze
  CONTADOR_TTL = 8.days.to_i

  before_action :reject_oversized_body
  before_action :authenticate_engine

  def create
    body = JSON.parse(request.raw_post)
    return head :bad_request unless body.is_a?(Hash) && fresh?(body)

    return head :ok unless eventos_lidos.include?(body['event']) && first_delivery?(body['id'])

    nossa?(body) ? enfileirar(body) : contar_alheia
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

  def nossa?(body)
    sessao = body['session']
    return false unless sessao.is_a?(String) && sessao.present?
    return caixa_nossa?(sessao) if body['event'] == EVENTO

    caixa_nossa?(sessao) || WhatsappHybrid::Connection.exists?(session_name: sessao)
  end

  def caixa_nossa?(sessao)
    Channel::Api.where("additional_attributes ->> 'provider' = 'waha'").exists?(["additional_attributes ->> 'session' = ?", sessao])
  end

  def contar_alheia
    chave = "#{SESSOES_ALHEIAS}:#{Date.current.iso8601}"
    ::Redis::Alfred.incr(chave)
    ::Redis::Alfred.expire(chave, CONTADOR_TTL)
  end

  def eventos_lidos
    ChatwootApp.enterprise? ? [EVENTO, EVENTO_DA_LIGACAO, EVENTO_DA_GRAVACAO] : [EVENTO]
  end

  def enfileirar(body)
    payload = body['payload'].is_a?(Hash) ? body['payload'] : {}
    return Waha::Ligacoes::StatusJob.perform_later(body['session'], payload.slice(*CAMPOS_DA_LIGACAO)) if body['event'] == EVENTO_DA_LIGACAO
    return Waha::Ligacoes::GravacaoJob.perform_later(body['session'], payload.slice(*CAMPOS_DA_GRAVACAO)) if body['event'] == EVENTO_DA_GRAVACAO

    Waha::Conexoes::EstadoDaSessaoJob.perform_later(body['session'], payload['status'].to_s, motivo(payload), Time.current.to_i)
  end

  # O motor põe o motivo em `payload.data.reason` (setStatus com dados); `payload.reason` também é lido.
  def motivo(payload)
    data = payload['data']
    reason = (data['reason'] if data.is_a?(Hash)) || payload['reason']
    reason.slice(*CAMPOS_DO_MOTIVO) if reason.is_a?(Hash)
  end
end
