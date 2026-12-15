require 'net/imap'
require 'net/smtp'

module Api::V1::InboxesHelper
  # #3793 (PR 5): o que deu errado no teste de conexão vira a mesma mensagem de antes e o motivo para a tela nova.
  # Cada linha: [exceções, chave da mensagem, código]. Vale a primeira que casa; o que não casa com nenhuma leva a
  # mensagem geral do lado (entrada ou saída) e o código de falha geral. Upgrade 4.20.3 (#3617): como no upstream,
  # nenhuma falha mostra a mensagem crua da exceção.
  FALHAS_DA_ENTRADA = [
    [[SocketError], 'errors.inboxes.imap.socket_error', 'entrada_servidor'],
    [[Net::IMAP::NoResponseError], 'errors.inboxes.imap.no_response_error', 'entrada_senha'],
    [[Errno::EHOSTUNREACH], 'errors.inboxes.imap.host_unreachable_error', 'entrada_servidor'],
    [[Net::OpenTimeout], 'errors.inboxes.imap.connection_timed_out_error', 'entrada_servidor'],
    [[Net::IMAP::Error], 'errors.inboxes.imap.connection_closed_error', 'entrada_falhou'],
    [[OpenSSL::SSL::SSLError], 'errors.inboxes.imap.ssl_error', 'entrada_servidor'],
    [[SystemCallError, IOError, Net::ReadTimeout], 'errors.inboxes.imap.connection_error', 'entrada_servidor']
  ].freeze

  FALHAS_DA_SAIDA = [
    [[Net::SMTPAuthenticationError], 'errors.inboxes.smtp.authentication_error', 'saida_senha'],
    # Upgrade 4.20.3 (#3617): como no upstream, tempo de leitura esgotado e conexão caída também são o servidor.
    [[SocketError, SystemCallError, IOError, Net::OpenTimeout, Net::ReadTimeout],
     'errors.inboxes.smtp.connection_error', 'saida_servidor'],
    [[OpenSSL::SSL::SSLError], 'errors.inboxes.smtp.ssl_error', 'saida_servidor'],
    [[Net::SMTPServerBusy, Net::SMTPSyntaxError, Net::SMTPFatalError, Net::SMTPUnknownError], 'errors.inboxes.smtp.smtp_error',
     'saida_recusou']
  ].freeze

  def inbox_name(channel)
    return channel.try(:bot_name) if channel.is_a?(Channel::Telegram)

    permitted_params[:name]
  end

  def validate_email_channel(attributes, channel_data = permitted_params(attributes)[:channel])
    conferir_servidores_informados(channel_data)
    validate_imap(channel_data)
    validate_smtp(channel_data)
  end

  private

  # #3793: o servidor informado passa pela régua mesmo quando o pedido não liga o teste de conexão (só o endereço novo).
  # O nome que não resolve segue como antes: o teste de conexão, quando houver, é que explica.
  def conferir_servidores_informados(channel_data)
    %i[imap_address smtp_address].each do |campo|
      next if channel_data[campo].blank?

      begin
        EmailConexao::ServidorInformado.ip!(channel_data[campo])
      rescue SocketError
        next
      end
    end
  rescue EmailConexao::ServidorInformado::Recusado
    raise servidor_recusado
  end

  def validate_imap(channel_data)
    return unless channel_data.key?('imap_enabled') && channel_data[:imap_enabled]

    # Validate the user-selected auth mechanism before opening the connection.
    authentication = Imap::Authentication.validate_user_configurable!(channel_data[:imap_authentication])

    # Use the same auth adapter as the fetch service so LOGIN uses the IMAP LOGIN command,
    # not SASL AUTH=LOGIN.
    check_imap_connection(channel_data, authentication)
  end

  def validate_smtp(channel_data)
    return unless channel_data.key?('smtp_enabled') && channel_data[:smtp_enabled]

    check_smtp_connection(channel_data)
  end

  def check_imap_connection(channel_data, authentication)
    imap = open_imap_connection(channel_data, authentication)
  rescue StandardError => e
    raise falha_do_teste(e, FALHAS_DA_ENTRADA, %w[entrada_falhou errors.inboxes.imap.connection_error],
                         address: channel_data[:imap_address], port: channel_data[:imap_port])
  ensure
    imap.disconnect if imap.present? && !imap.disconnected?
    Rails.logger.error "[Api::V1::InboxesHelper] check_imap_connection failed with #{e.message}" if e.present?
  end

  # O servidor recusado pela régua vem antes da tabela: é um motivo só, venha de onde vier.
  def falha_do_teste(erro, tabela, geral, **valores)
    return servidor_recusado if erro.is_a?(EmailConexao::ServidorInformado::Recusado)

    _classes, chave, codigo = tabela.find { |classes, _chave, _codigo| classes.any? { |classe| erro.is_a?(classe) } }
    codigo_geral, chave_geral = geral
    falha(I18n.t(chave || chave_geral, **valores), codigo || codigo_geral)
  end

  # #3793 (PR 5): a mesma mensagem de antes, com o motivo para a tela nova.
  def falha(mensagem, codigo)
    EmailConexao::FalhaNoTeste.new(mensagem, codigo)
  end

  # O servidor informado que o painel não aceita: um motivo só, antes de qualquer conexão.
  def servidor_recusado
    falha(I18n.t('errors.inboxes.servidor_recusado'), 'servidor_recusado')
  end

  def open_imap_connection(channel_data, authentication)
    imap = build_imap_connection(channel_data)
    Imap::Authentication.authenticate!(imap, authentication, channel_data[:imap_login], channel_data[:imap_password])
    imap
  end

  def build_imap_connection(channel_data)
    EmailConexao::ServidorInformado.imap(channel_data[:imap_address], port: channel_data[:imap_port], ssl: channel_data[:imap_enable_ssl])
  end

  def check_smtp_connection(channel_data)
    smtp = EmailConexao::ServidorInformado.smtp(channel_data[:smtp_address], channel_data[:smtp_port])
    set_smtp_encryption(channel_data, smtp)
    smtp.open_timeout = 10
    smtp.start(channel_data[:smtp_domain], channel_data[:smtp_login], channel_data[:smtp_password],
               channel_data[:smtp_authentication]&.to_sym || :login)
    smtp.finish
  rescue StandardError => e
    raise falha_do_teste(e, FALHAS_DA_SAIDA, %w[saida_falhou errors.inboxes.smtp.smtp_error])
  end

  def set_smtp_encryption(channel_data, smtp)
    if channel_data[:smtp_enable_ssl_tls]
      set_smtp_ssl_method(smtp, :enable_tls, channel_data[:smtp_openssl_verify_mode])
    elsif channel_data[:smtp_enable_starttls_auto]
      set_smtp_ssl_method(smtp, :enable_starttls_auto, channel_data[:smtp_openssl_verify_mode])
    end
  end

  def set_smtp_ssl_method(smtp, method, openssl_verify_mode)
    return unless smtp.respond_to?(method)

    context = enable_openssl_mode(openssl_verify_mode) if openssl_verify_mode
    context ? smtp.send(method, context) : smtp.send(method)
  end

  def enable_openssl_mode(smtp_openssl_verify_mode)
    openssl_verify_mode = "OpenSSL::SSL::VERIFY_#{smtp_openssl_verify_mode.upcase}".constantize if smtp_openssl_verify_mode.is_a?(String)
    context = Net::SMTP.default_ssl_context
    context.verify_mode = openssl_verify_mode
    context
  end

  def account_channels_method
    {
      'web_widget' => Current.account.web_widgets,
      'api' => Current.account.api_channels,
      'email' => Current.account.email_channels,
      'line' => Current.account.line_channels,
      'telegram' => Current.account.telegram_channels,
      'whatsapp' => Current.account.whatsapp_channels,
      'sms' => Current.account.sms_channels
    }[permitted_params[:channel][:type]]
  end
end
