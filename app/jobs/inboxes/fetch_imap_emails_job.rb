require 'net/imap'

class Inboxes::FetchImapEmailsJob < MutexApplicationJob
  queue_as :scheduled_jobs

  # Rede, provedor fora ou resposta estranha do servidor: voltam sozinhas, e a caixa só fica instável (#3793 PR 7).
  FALHAS_PASSAGEIRAS = [
    *ExceptionList::IMAP_EXCEPTIONS, IOError, OpenSSL::SSL::SSLError, Net::IMAP::NoResponseError, Net::IMAP::BadResponseError,
    Net::IMAP::InvalidResponseError, Net::IMAP::ResponseParseError, Net::IMAP::ResponseReadError, Net::IMAP::ResponseTooLargeError
  ].freeze

  def perform(channel, interval = 1)
    @inicio = Time.current
    Rails.logger.info "[IMAP::FETCH_EMAIL_SERVICE] Job started for inbox #{channel.inbox.id}"

    return log_skipped_fetch(channel) unless should_fetch_email?(channel)

    fetch_mails_with_lock(channel, interval)
  rescue Imap::LoginRecusado => e
    login_recusado(channel, e)
  rescue EmailConexao::ServidorInformado::Recusado
    servidor_recusado(channel)
  rescue *FALHAS_PASSAGEIRAS => e
    Rails.logger.error "Error for email channel - #{channel.inbox.id} : #{e.class}: #{e.message}"
    channel.instavel!
  rescue LockAcquisitionError
    Rails.logger.error "Lock failed for #{channel.inbox.id}"
  rescue StandardError => e
    handle_unexpected_error(e, channel)
  end

  private

  def should_fetch_email?(channel)
    channel.imap_enabled? && !channel.reauthorization_required?
  end

  # #3794 — o servidor recusou o login. Na caixa de senha, com o código de autenticação, a caixa cai na hora (e é
  # testada de novo a cada 15 min); sem ele (limite de conexões, servidor ocupado), fica só no log, como antes, e a
  # próxima leitura tenta. Na caixa do Google ou da Microsoft não cai: o token acabou de ser renovado, o NO do XOAUTH2
  # pode ser passageiro, e a queda dessas caixas vem da renovação do token (oauth_recusado). Conta como instável (#3793
  # PR 7): se durar 15 minutos, a tela avisa.
  def login_recusado(channel, error)
    Rails.logger.error "[IMAP::FETCH_EMAIL_SERVICE] Login refused for inbox #{channel.inbox.id} : #{error.message}"
    return channel.instavel! if channel.provider.present?

    motivo = Imap::QuedaDaConexao.do_login(error)
    motivo ? channel.queda!(motivo) : channel.instavel!
  end

  # #3836 — o servidor informado caiu na rede interna (a régua do cadastro, agora em cada conexão): ler de novo não
  # resolve. A caixa cai na hora, com o motivo; volta quando o dono salva o endereço certo (InboxesController#update).
  def servidor_recusado(channel)
    Rails.logger.error "[IMAP::FETCH_EMAIL_SERVICE] Server address refused for inbox #{channel.inbox.id}"
    channel.queda!('servidor_recusado')
  end

  # #3794 — passageira não conta; a que não volta sozinha marca na hora (invalid_grant, na segunda seguida).
  def oauth_recusado(channel, error)
    Rails.logger.error "[IMAP::FETCH_EMAIL_SERVICE] OAuth error for inbox #{channel.inbox.id} : #{error.message}"
    motivo = Imap::QuedaDaConexao.do_oauth(error)
    return channel.instavel! if motivo == :passageira || chave_trocada_nesta_leitura?(channel, motivo)
    return channel.authorization_error! if motivo.nil?
    return channel.authorization_error! unless channel.queda_confirmada?(motivo)

    channel.queda!(motivo)
  end

  # #3794 — o token venceu e a caixa não tem refresh_token: só entrar de novo resolve, então cai na hora, com o motivo de
  # entrar de novo. Antes ia só para o Sentry, e a caixa parava calada. Relê a caixa: se alguém a reconectou durante esta
  # leitura, o refresh_token novo já está lá, e a próxima leitura usa: nada é marcado.
  def sem_refresh_token(channel)
    Rails.logger.error "[IMAP::FETCH_EMAIL_SERVICE] Missing refresh token for inbox #{channel.inbox.id}"
    return if channel.reload.provider_config.to_h['refresh_token'].present?

    channel.queda!('acesso_revogado')
  end

  # #3793 PR 7 — a chave da conta foi salva enquanto esta leitura pedia o token com o segredo antigo: a recusa é do
  # segredo velho, e a próxima leitura já usa o novo. Sem isto, a caixa pararia logo depois da renovação.
  def chave_trocada_nesta_leitura?(channel, motivo)
    return false unless motivo == 'chave_recusada'

    chave = AccountEmailOauthApp.find_by(account_id: channel.account_id, provider: channel.provider)
    chave.present? && chave.updated_at >= @inicio
  end

  def handle_unexpected_error(error, channel)
    Rails.logger.error "[IMAP::FETCH_EMAIL_SERVICE] Unexpected error for inbox #{channel.inbox.id} : #{error.class} - #{error.message}"
    ChatwootExceptionTracker.new(error, account: channel.account).capture_exception
  end

  # #3794 (D14): a rodada volta até a última leitura completa, se for mais que o pedido.
  def fetch_mails_with_lock(channel, interval)
    interval = [interval.to_i, channel.dias_para_ler].max
    inbox_id = channel.inbox.id
    key = format(::Redis::Alfred::EMAIL_MESSAGE_MUTEX, inbox_id: inbox_id)
    success = false
    started_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)

    Rails.logger.info "[IMAP::FETCH_EMAIL_SERVICE] Attempting lock for inbox #{inbox_id}"
    with_lock(key, 5.minutes) do
      Rails.logger.info "[IMAP::FETCH_EMAIL_SERVICE] Lock acquired for inbox #{inbox_id}"
      success = process_email_for_channel(channel, interval)
    end

    duration = (Process.clock_gettime(Process::CLOCK_MONOTONIC) - started_at).round(1)
    if success
      channel.conexao_ok!(leu_tudo: !@rodada_incompleta)
      Rails.logger.info "[IMAP::FETCH_EMAIL_SERVICE] Job completed for inbox #{inbox_id} in #{duration}s"
    else
      Rails.logger.error "[IMAP::FETCH_EMAIL_SERVICE] Job completed with authorization error for inbox #{inbox_id} in #{duration}s"
    end
  end

  def log_skipped_fetch(channel)
    Rails.logger.info "[IMAP::FETCH_EMAIL_SERVICE] Skipping fetch for #{channel.inbox.id} : " \
                      "imap_enabled: #{channel.imap_enabled?}, reauthorization_required: #{channel.reauthorization_required?}"
  end

  def process_email_for_channel(channel, interval)
    servico = servico_de_leitura(channel, interval)
    inbound_emails = servico.perform

    Rails.logger.info "[IMAP::FETCH_EMAIL_SERVICE] Fetched #{inbound_emails.length} new emails for inbox #{channel.inbox.id}"
    # #3794 (D14): a marca da última leitura só avança quando nada ficou para trás (teto atingido ou e-mail que falhou).
    @rodada_incompleta = servico.try(:cortada?).present?

    inbound_emails.each do |inbound_mail|
      process_mail(inbound_mail, channel)
    end

    Rails.logger.info "[IMAP::FETCH_EMAIL_SERVICE] Finished processing fetched emails for inbox #{channel.inbox.id}"
    true
  rescue OAuth2::Error => e
    oauth_recusado(channel, e)
    false
  rescue BaseRefreshOauthTokenService::SemRefreshToken
    sem_refresh_token(channel)
    false
  end

  def servico_de_leitura(channel, interval)
    if channel.microsoft?
      Imap::MicrosoftFetchEmailService.new(channel: channel, interval: interval)
    elsif channel.google?
      Imap::GoogleFetchEmailService.new(channel: channel, interval: interval)
    else
      Imap::FetchEmailService.new(channel: channel, interval: interval)
    end
  end

  def should_skip_email?(message_id)
    failure_count = Rails.cache.read("email_failures:#{message_id}") || 0
    failure_count >= 3
  end

  def mark_email_as_failed(message_id)
    failure_count = Rails.cache.read("email_failures:#{message_id}") || 0
    Rails.cache.write("email_failures:#{message_id}", failure_count + 1, expires_in: 6.hours)
  end

  def process_mail(inbound_mail, channel)
    # Skip if this email has failed multiple times recently
    if should_skip_email?(inbound_mail.message_id)
      Rails.logger.warn "[IMAP] Skipping problematic email: #{inbound_mail.message_id}"
      return
    end

    begin
      Timeout.timeout(email_processing_timeout) do
        Imap::ImapMailbox.new.process(inbound_mail, channel)
      end
    rescue Timeout::Error
      @rodada_incompleta = true
      mark_email_as_failed(inbound_mail.message_id)
      Rails.logger.error "[IMAP] Email processing timeout (#{email_processing_timeout}s): #{inbound_mail.message_id}"
    rescue StandardError => e
      @rodada_incompleta = true
      mark_email_as_failed(inbound_mail.message_id)
      Rails.logger.error "[IMAP] Failed to process email #{inbound_mail.message_id}: #{e.message}"
      ChatwootExceptionTracker.new(e, account: channel.account).capture_exception
    end
  end

  def email_processing_timeout
    GlobalConfigService.load('EMAIL_PROCESSING_TIMEOUT_SECONDS', 60).to_i
  end
end
