class BaseRefreshOauthTokenService
  # #3794 — a caixa não tem refresh_token: só entrar de novo resolve. Continua um RuntimeError, com a mesma mensagem, para
  # quem já o tratava (agenda, envio).
  class SemRefreshToken < RuntimeError; end

  pattr_initialize [:channel!]

  # Additional references: https://gitlab.com/gitlab-org/ruby/gems/gitlab-mail_room/-/blob/master/lib/mail_room/microsoft_graph/connection.rb
  # #3794 — token guardado vazio também renova: a caixa se conserta sozinha, em vez de parar sem aviso.
  def access_token
    return provider_config[:access_token] if provider_config[:access_token].present? && !access_token_expired?

    refreshed_tokens = refresh_tokens
    refreshed_tokens[:access_token]
  end

  def access_token_expired?
    expiry = provider_config[:expires_on]

    return true if expiry.blank?

    # Adding a 5 minute window to expiry check to avoid any race
    # conditions during the fetch operation. This would assure that the
    # tokens are updated when we fetch the emails.
    Time.current.utc >= DateTime.parse(expiry) - 5.minutes
  end

  # Refresh the access tokens using the refresh token
  # Refer: https://github.com/microsoftgraph/msgraph-sample-rubyrailsapp/tree/b4a6869fe4a438cde42b161196484a929f1bee46
  def refresh_tokens
    raise SemRefreshToken, 'A refresh_token is not available' if provider_config[:refresh_token].blank?

    oauth_strategy = build_oauth_strategy
    token_service = build_token_service(oauth_strategy)

    new_tokens = token_service.refresh!(refresh_params).to_hash.slice(:access_token, :refresh_token, :expires_at)

    update_channel_provider_config(new_tokens)
    # jsonb volta com chave string; o memo indiferente evita nil em `[:access_token]` (#1391).
    @provider_config = channel.reload.provider_config.with_indifferent_access
  end

  # Provedores multi-recurso (Microsoft v2) fixam o escopo do recurso no refresh.
  def refresh_params
    {}
  end

  def update_channel_provider_config(new_tokens)
    # #3794 — junta em vez de trocar: o que mais estiver guardado na caixa não some na renovação.
    channel.provider_config = channel.provider_config.to_h.stringify_keys.merge(
      'access_token' => new_tokens[:access_token],
      'refresh_token' => new_tokens[:refresh_token].presence || provider_config[:refresh_token],
      'expires_on' => Time.at(new_tokens[:expires_at]).utc.to_s
    )
    channel.save!
  end

  private

  def build_oauth_strategy
    raise NotImplementedError
  end

  def provider_config
    @provider_config ||= channel.provider_config.with_indifferent_access
  end

  # Builds the token service using OAuth2
  def build_token_service(oauth_strategy)
    OAuth2::AccessToken.new(
      oauth_strategy.client,
      provider_config[:access_token],
      refresh_token: provider_config[:refresh_token]
    )
  end
end
