class Instagram::Testers::OauthBinding
  TTL = 15.minutes
  STATE_VERSION = 2

  # FRONTEND_URL is the configured OAuth callback base, never a request Host.
  # Require it explicitly: localhost fallback would collapse distinct installs.
  def self.installation
    uri = URI.parse(ENV.fetch('FRONTEND_URL'))
    valid = %w[http https].include?(uri.scheme) && uri.host.present? && uri.userinfo.nil? && uri.query.nil? && uri.fragment.nil?
    raise Instagram::Testers::Error, 'meta_unavailable' unless valid

    Digest::SHA256.hexdigest("#{uri.scheme}://#{uri.host.downcase}:#{uri.port}#{uri.path.delete_suffix('/')}")
  rescue KeyError, URI::InvalidURIError
    raise Instagram::Testers::Error.new('meta_unavailable'), cause: nil
  end

  def self.prepare(token:, account_id:, actor_id:)
    configuration = Instagram::Testers::Configuration.new(account_id: account_id)
    configuration.ensure_available!
    Instagram::Testers::RateLimiter.check!(account_id: account_id, actor_id: actor_id)
    selected = Instagram::Testers::Selection.new(account_id: account_id, actor_id: actor_id, app_id: configuration.app_id).verify(token)
    status = Instagram::Testers::Client.new(configuration: configuration).status(selected.fetch('id'))
    raise Instagram::Testers::Error, 'invalid_selection' unless status == 'accepted'

    selected
  end

  def self.claim!(payload)
    validate_payload!(payload)
    validate_selection!(payload) if payload.key?('tester_selection')
    account = authorize!(payload)

    key = "instagram:oauth:#{payload.fetch('installation')}:#{Digest::SHA256.hexdigest(payload.fetch('jti'))}"
    raise Instagram::Testers::Error, 'invalid_selection' unless Redis::Alfred.set(key, 'used', nx: true, ex: TTL.to_i * 2)

    account
  rescue Redis::BaseError, ConnectionPool::TimeoutError
    raise Instagram::Testers::Error.new('meta_unavailable'), cause: nil
  end

  # Reload membership and policy both before token exchange and after provider
  # requests, before writing. This uses Enterprise custom-role permissions too.
  def self.authorize!(payload)
    Account.uncached do
      account = Account.find_by(id: payload.fetch('sub'))
      raise Instagram::Testers::Error, 'forbidden' unless account&.active? && account.feature_enabled?('channel_instagram')

      membership = account.account_users.lock.find_by(user_id: payload.fetch('actor_id'))
      raise Instagram::Testers::Error, 'forbidden' unless membership

      context = { user: membership.user, account: account, account_user: membership }
      raise Instagram::Testers::Error, 'forbidden' unless InboxPolicy.new(context, Inbox).create?

      authorize_connection!(account, membership, payload)

      account
    end
  end

  def self.authorize_connection!(account, membership, payload)
    # Trocar a credencial de uma caixa que existe pede integration_manage, como no link (AuthorizationsController); a
    # função pode ter perdido a chave durante o login (#3492).
    raise Instagram::Testers::Error, 'forbidden' if payload.key?('inbox_id') && !membership.permission_granted?('integration_manage')

    valid = if payload.key?('inbox_id')
              account.inboxes.exists?(id: payload.fetch('inbox_id'), channel_type: 'Channel::Instagram')
            else
              !account.feature_enabled?('instagram_assisted_onboarding') || payload.key?('tester_selection')
            end
    raise Instagram::Testers::Error, 'invalid_selection' unless valid
  end

  def self.validate_payload!(payload)
    valid = payload.is_a?(Hash) && valid_context?(payload) && valid_timing?(payload) &&
            payload['jti'].is_a?(String) && payload['jti'].length == 36 && valid_reauthorization?(payload)
    raise Instagram::Testers::Error, 'invalid_selection' unless valid
  end

  def self.valid_context?(payload)
    payload['state_version'] == STATE_VERSION && payload['installation'] == installation &&
      payload.values_at('sub', 'actor_id').all? { |id| id.is_a?(Integer) && id.positive? }
  end

  def self.validate_selection!(payload)
    selected = payload['tester_selection']
    scope = { 'account_id' => payload.fetch('sub').to_s, 'actor_id' => payload.fetch('actor_id').to_s,
              'installation' => payload.fetch('installation') }
    valid = Instagram::Testers::Validation.target?(selected) && Instagram::Testers::Validation.id?(selected['app_id']) &&
            scope.all? { |key, value| selected[key] == value }
    raise Instagram::Testers::Error, 'invalid_selection' unless valid

    configuration = Instagram::Testers::Configuration.new(account_id: payload.fetch('sub'))
    configuration.ensure_available!
    raise Instagram::Testers::Error, 'invalid_selection' unless configuration.app_id == selected['app_id']
  end

  def self.valid_reauthorization?(payload)
    # Sem caixa é conexão nova; a volta para Anúncios da Meta só existe reautorizando uma caixa (#2199/#2196).
    return payload['return_to'] != 'meta_ads' && !payload.key?('ad_id') && !payload.key?('post_id') unless payload.key?('inbox_id')

    valid_inbox_target?(payload) && reauthorization_return_to?(payload['return_to']) &&
      !payload.key?('tester_selection') && valid_return_ids?(payload)
  end

  # Os ids da volta (#2196 e #3492): o anúncio e o post.
  def self.valid_return_ids?(payload)
    valid_ad_id?(payload) && valid_post_id?(payload)
  end

  def self.valid_inbox_target?(payload)
    payload['inbox_id'].is_a?(Integer) && payload['inbox_id'].positive? && Instagram::Testers::Validation.id?(payload['instagram_id'])
  end

  # O anúncio de volta (#2196) só existe na volta a Anúncios da Meta, num purpose que volta a um anúncio (`ad: true`), e
  # só de dígitos (entra no endereço de volta).
  def self.valid_ad_id?(payload)
    return !volta_com?(payload, :ad_id) unless payload.key?('ad_id')

    payload['return_to'] == 'meta_ads' && Instagram::IntegrationHelper::REAUTH_PURPOSES.dig(payload['purpose'], :ad) == true &&
      ad_id?(payload['ad_id'])
  end

  # O post de volta (#3492): o mesmo, num purpose que volta a um post (`post: true`).
  def self.valid_post_id?(payload)
    return !volta_com?(payload, :post_id) unless payload.key?('post_id')

    payload['return_to'] == 'meta_ads' && Instagram::IntegrationHelper::REAUTH_PURPOSES.dig(payload['purpose'], :post) == true &&
      ad_id?(payload['post_id'])
  end

  # O caminho de volta do purpose leva este id (#3492): sem ele, o endereço sairia quebrado.
  def self.volta_com?(payload, id)
    Instagram::IntegrationHelper::REAUTH_PURPOSES.dig(payload['purpose'], :return_path).to_s.include?("%<#{id}>")
  end

  # Id de anúncio (e de post, #3492): 1 a 32 dígitos.
  def self.ad_id?(value)
    value.is_a?(String) && value.length.between?(1, 32) && value.each_char.all? { |char| char.between?('0', '9') }
  end

  # Pela própria caixa ou por Anúncios da Meta com escopo a mais (#2199/#2196). O purpose e a flag dele são conferidos
  # ao assinar o state: um state assinado com a flag ligada ainda vale até expirar (TTL), mesmo se a flag desligar.
  def self.reauthorization_return_to?(return_to)
    %w[inbox meta_ads].include?(return_to)
  end

  def self.valid_timing?(payload)
    payload['exp'].is_a?(Integer) && payload['iat'].is_a?(Integer) && payload['exp'] > Time.current.to_i &&
      payload['iat'] <= Time.current.to_i && (payload['exp'] - payload['iat']).between?(1, TTL.to_i)
  end

  private_class_method :authorize_connection!, :valid_context?, :validate_selection!, :valid_reauthorization?,
                       :valid_inbox_target?, :reauthorization_return_to?, :valid_return_ids?, :valid_ad_id?, :valid_post_id?,
                       :volta_com?, :valid_timing?
end
