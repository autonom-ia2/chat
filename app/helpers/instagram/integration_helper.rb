module Instagram::IntegrationHelper
  REQUIRED_SCOPES = %w[instagram_business_basic instagram_business_manage_messages].freeze
  # Reautorização que sai de Anúncios da Meta (return_to 'meta_ads') pedindo um escopo a mais, até a Meta aprovar o
  # escopo e ele entrar em REQUIRED_SCOPES. O servidor decide o escopo pelo `purpose`, nunca o front; só com a flag
  # dele ligada. `return_query` é a aba para onde a pessoa volta e `return_path` a tela, quando não é Anúncios da Meta
  # (lista fixa: nunca endereço livre). `resultado: true` (#4093): a volta leva `conexao=ok|nao_deu`, e a falha também
  # volta para a tela de onde a pessoa saiu, em vez da tela de nova caixa.
  # Contrato comum com o #2196 (comentários dos anúncios no Instagram), que soma a entrada dele.
  # - meta_ads_organico (#2199): Seus posts.
  # - seus_posts (#2304): a página própria Seus posts, em Crescer, no perfil da caixa.
  # - seus_posts_comentarios (#2305): a mesma página com os comentários de cada post; pede os números e os
  #   comentários juntos, para a nova autorização não perder os números.
  # - post_comentarios e conversa_comentario (#4093): o post aberto (`post_id`) e a conversa que nasceu de um comentário
  #   (`conversation_id`, só em purpose com `conversa: true`).
  # - meta_ads_comentarios_instagram (#2196): comentários do anúncio, na aba Resultado; volta ao anúncio (`ad_id`, só
  #   em purpose com `ad: true`).
  # - cuidado_anuncio e cuidado_post (#3492): "Conectar o Instagram" em Cuidar dos comentários reconecta a mesma caixa
  #   e volta para a tela do cuidado: do anúncio (`ad_id` no caminho) ou do post (`post_id`, só em purpose com
  #   `post: true`; o perfil é o canal da própria caixa).
  # Quem pede comentários pede também os números, para a autorização nova não perder os números da mesma caixa. A caixa do
  # login único dos Anúncios (#2406) também entra: a volta a leva ao login do Instagram, que tem a permissão de
  # comentários (a volta documentada do #2406).
  NUMEROS_E_COMENTARIOS = %w[instagram_business_manage_insights instagram_business_manage_comments].freeze
  REAUTH_PURPOSES = {
    'meta_ads_organico' => { flag: 'meta_ads_organico', scopes: %w[instagram_business_manage_insights], return_query: 'aba=organico' },
    'seus_posts' => { flag: 'seus_posts', scopes: %w[instagram_business_manage_insights], resultado: true,
                      return_path: 'seus-posts', return_query: 'perfil=instagram-%<canal_id>s' },
    'seus_posts_comentarios' => { flag: 'seus_posts_comentarios', scopes: NUMEROS_E_COMENTARIOS, resultado: true,
                                  return_path: 'seus-posts', return_query: 'perfil=instagram-%<canal_id>s' },
    'post_comentarios' => { flag: 'seus_posts_comentarios', scopes: NUMEROS_E_COMENTARIOS, post: true, resultado: true,
                            return_path: 'seus-posts/%<post_id>s', return_query: 'perfil=instagram-%<canal_id>s' },
    'conversa_comentario' => { flag: 'meta_ads_comentarios_ia', scopes: NUMEROS_E_COMENTARIOS, conversa: true, resultado: true,
                               return_path: 'conversations/%<conversation_id>s' },
    'meta_ads_comentarios_instagram' => { flag: 'meta_ads_comentarios_instagram', scopes: NUMEROS_E_COMENTARIOS,
                                          return_query: 'aba=resultado', ad: true, resultado: true },
    'cuidado_anuncio' => { flag: 'meta_ads_comentarios_ia', scopes: NUMEROS_E_COMENTARIOS, ad: true, resultado: true,
                           return_path: 'campaigns/meta-ads/anuncios/%<ad_id>s/cuidar' },
    'cuidado_post' => { flag: 'meta_ads_comentarios_ia', scopes: NUMEROS_E_COMENTARIOS, post: true, resultado: true,
                        return_path: 'seus-posts/%<post_id>s/cuidar', return_query: 'perfil=instagram-%<canal_id>s' }
  }.freeze

  # Generates a signed JWT token for Instagram integration
  #
  # @param account_id [Integer] The account ID to encode in the token
  # @param actor_id [Integer] The user who is authorized to manage account inboxes
  # @param return_to [String, nil] Optional onboarding return hint
  # @param reauth [Hash] inbox: a caixa que se reautoriza; purpose: a entrada de REAUTH_PURPOSES (#2199/#2196);
  #   ad_id, post_id e conversation_id: o anúncio, o post ou a conversa para onde a pessoa volta (só dígitos, conferidos
  #   por quem chama; Instagram::Testers::OauthBinding::RETURN_IDS)
  # @return [String, nil] The bound JWT token or nil if signing/configuration fails
  def generate_instagram_token(account_id, return_to = nil, actor_id:, tester_selection: nil, **reauth)
    return if client_secret.blank?

    payload = token_payload(account_id, return_to, actor_id: actor_id, tester_selection: tester_selection, **reauth)
    JWT.encode(payload, client_secret, 'HS256')
  rescue StandardError
    Rails.logger.error('Instagram token generation failed')
    nil
  end

  def token_payload(account_id, return_to = nil, actor_id:, tester_selection: nil, **reauth)
    payload = { sub: account_id, actor_id: actor_id, state_version: Instagram::Testers::OauthBinding::STATE_VERSION,
                installation: Instagram::Testers::OauthBinding.installation, iat: Time.current.to_i,
                exp: (Time.current + Instagram::Testers::OauthBinding::TTL).to_i, jti: SecureRandom.uuid }
    payload[:return_to] = return_to if return_to.present?
    payload[:tester_selection] = tester_selection if tester_selection
    reauth_payload(payload, **reauth)
  end

  def reauth_payload(payload, inbox: nil, purpose: nil, **return_ids)
    payload[:purpose] = purpose if purpose
    payload.merge!(return_ids.slice(*Instagram::Testers::OauthBinding::RETURN_IDS.keys).compact)
    if inbox
      payload[:inbox_id] = inbox.id
      payload[:instagram_id] = inbox.channel.instagram_id
    end
    payload
  end

  def instagram_authorization_url(oauth_state, extra_scopes: [])
    instagram_client.auth_code.authorize_url(
      {
        redirect_uri: "#{base_url}/instagram/callback",
        scope: (REQUIRED_SCOPES + extra_scopes).join(','),
        enable_fb_login: '0',
        force_reauth: 'true',
        response_type: 'code',
        state: oauth_state
      }
    )
  end

  # Verifies and decodes a Instagram JWT token
  #
  # @param token [String] The JWT token to verify
  # @return [Integer, nil] The account ID from the token or nil if invalid
  def verify_instagram_token(token)
    return if token.blank? || client_secret.blank?

    decode_token(token, client_secret)&.dig('sub')
  end

  # Reads the onboarding return hint from a Instagram JWT token, if present.
  def instagram_token_return_to(token)
    return if token.blank? || client_secret.blank?

    decode_token(token, client_secret)&.dig('return_to')
  end

  def instagram_token_payload(token)
    return if token.blank? || client_secret.blank?

    decode_token(token, client_secret)
  end

  private

  # Fork (upgrade 4.20.1, #3120): no INSTAGRAM_UNIFIED_APP_SECRET fallback and no configuration_id in the state (#16645).
  def client_secret
    @client_secret ||= GlobalConfigService.load('INSTAGRAM_APP_SECRET', nil)
  end

  def decode_token(token, secret)
    payload = JWT.decode(token, secret, true, algorithm: 'HS256', verify_expiration: true).first
    Instagram::Testers::OauthBinding.validate_payload!(payload)
    payload
  rescue StandardError
    Rails.logger.error('Instagram token verification failed')
    nil
  end
end
