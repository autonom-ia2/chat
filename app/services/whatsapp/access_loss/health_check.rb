# #2907 — A checagem de saúde (a cada 6 h pelo `HealthSyncScheduler`, e quando alguém abre a Saúde da conta) passa a
# contar o erro de autorização da Graph. No segundo erro de autorização sem checagem boa no meio
# (`Reauthorizable::AUTHORIZATION_ERROR_THRESHOLD`; erro de outro tipo, como 5xx, não zera nem soma), a caixa fica "precisa
# reconectar": acende o aviso do menu, manda o e-mail aos administradores e o evento da caixa.
#
# Uma checagem boa apaga só o que a contagem marcou. O aviso que veio do webhook da Meta (`AccountUpdateJob`, marca
# `GuideAlert::PELA_META`, mesmo que a contagem também tenha subido) fica até a reconexão ou o ACCOUNT_RECONNECTED:
# depois de um ACCOUNT_OFFBOARDED a Graph ainda pode ler o número enquanto o envio falha. Prepended em
# `Whatsapp::HealthService`.
#
# #3980 — A Graph também responde bem com o número fora do ar: `status: DISCONNECTED` (o número saiu da Meta, por exemplo ao
# ser registrado em outro aparelho). Na checagem de saúde isso conta como perda de acesso, igual ao erro de autorização. O
# cadastro também lê a saúde, e ali DISCONNECTED não conta: o número novo pode demorar a aparecer conectado.
#
# Enquanto o número está fora do ar, a saúde é relida a cada 10 minutos, também depois de marcada a caixa, para a marca
# sair logo que o número volta. Uma trava no Redis mantém uma releitura por canal, e a caixa já marcada não soma outro
# sinal: cada sinal acima do limite manda o e-mail de novo. `FORA_DO_AR` guarda que a marca veio daqui, e o que o cliente
# escreve continua entrando (`InboundWhileOffline`).
module Whatsapp::AccessLoss::HealthCheck
  NUMERO_FORA_DO_AR = 'DISCONNECTED'.freeze
  NOVA_LEITURA = 10.minutes
  RELENDO = 'whatsapp:access_loss:relendo:%<channel_id>s'.freeze
  FORA_DO_AR = 'whatsapp:access_loss:fora_do_ar:%<channel_id>s'.freeze

  def self.fora_do_ar?(channel) = ::Redis::Alfred.get(format(FORA_DO_AR, channel_id: channel.id)).present?

  def sync_health_status!(...)
    @checagem = true
    super
  ensure
    @checagem = false
  end

  private

  def fetch_health_status_with_error(...)
    sinais = @channel&.authorization_error_count
    health_status, error = super
    record_reading(health_status, error, sinais)
    [health_status, error]
  rescue Whatsapp::HealthService::ApiError => e
    record_access_error(e)
    raise
  end

  # O número fora do ar vem antes do erro: a leitura da WABA pode falhar depois de o número já ter respondido.
  def record_reading(health_status, error, sinais)
    fora_do_ar = health_status[:status] == NUMERO_FORA_DO_AR
    return record_number_offline if fora_do_ar && @checagem
    return record_access_error(error) if error

    # Um sinal que entrou durante esta leitura é mais novo que ela: quem decide é a próxima.
    record_access_ok if !fora_do_ar && sinais == @channel.authorization_error_count
  end

  def record_access_error(error)
    return unless error.is_a?(Whatsapp::HealthService::ApiError) && error.authorization_error?

    @channel.authorization_error!
    Whatsapp::AccessLoss::GuideAlert.avisar!(@channel) if @channel.reauthorization_required?
  end

  def record_number_offline
    unless @channel.reauthorization_required?
      ::Redis::Alfred.set(format(FORA_DO_AR, channel_id: @channel.id), 1)
      @channel.authorization_error!
    end
    Whatsapp::AccessLoss::GuideAlert.avisar!(@channel) if @channel.reauthorization_required?
    return unless ::Redis::Alfred.set(format(RELENDO, channel_id: @channel.id), 1, nx: true, ex: (NOVA_LEITURA - 1.minute).to_i)

    Channels::Whatsapp::HealthSyncJob.set(wait: NOVA_LEITURA).perform_later(@channel)
  end

  def record_access_ok
    # Marcada pela Meta: não apaga. Repete o aviso do Guia (idempotente), caso a entrega da hora tenha falhado.
    return Whatsapp::AccessLoss::GuideAlert.avisar!(@channel) if Whatsapp::AccessLoss::GuideAlert.marcado_pela_meta?(@channel)

    @channel.reauthorized! if @channel.authorization_error_count.positive?
  end
end
