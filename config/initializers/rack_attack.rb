class Rack::Attack
  ### Configure Cache ###

  # If you don't want to use Rails.cache (Rack::Attack's default), then
  # configure it here.
  #
  # Note: The store is only used for throttling (not blocklisting and
  # safelisting). It must implement .increment and .write like
  # ActiveSupport::Cache::Store

  # Rack::Attack.cache.store = ActiveSupport::Cache::MemoryStore.new

  # https://github.com/rack/rack-attack/issues/102
  # Rails 7.1 automatically adds its own ConnectionPool around RedisCacheStore.
  # Because `$velma` is *already* a ConnectionPool, double-wrapping causes
  # Redis calls like `get` to hit the outer wrapper and explode.
  # `pool: false` tells Rails to skip its internal pool and use ours directly.
  # TODO: We can use build in connection pool in future upgrade
  Rack::Attack.cache.store = ActiveSupport::Cache::RedisCacheStore.new(redis: $velma, pool: false)

  class Request < ::Rack::Request
    # You may need to specify a method to fetch the correct remote IP address
    # if the web server is behind a load balancer.
    def remote_ip
      @remote_ip ||= (env['action_dispatch.remote_ip'] || ip).to_s
    end

    def allowed_ip?
      default_allowed_ips = ['127.0.0.1', '::1']
      env_allowed_ips = ENV.fetch('RACK_ATTACK_ALLOWED_IPS', '').split(',').map(&:strip)
      (default_allowed_ips + env_allowed_ips).include?(remote_ip)
    end

    # Rails allows paths with extensions and trailing slashes, so compare against a normalized path.
    # For example, /auth, /auth.json, and /auth/ should all use the same throttle.
    def path_without_extensions
      normalized_path = path[/^[^.]+/]
      normalized_path == '/' ? normalized_path : normalized_path.sub(%r{/+\z}, '')
    end
  end

  ### Safelist IPs from Environment Variable ###
  #
  # This block ensures requests from any IP present in RACK_ATTACK_ALLOWED_IPS
  # will bypass Rack::Attack’s throttling rules.
  #
  # Example: RACK_ATTACK_ALLOWED_IPS="127.0.0.1,::1,192.168.0.10"

  Rack::Attack.safelist('trusted IPs', &:allowed_ip?)

  # Safelist health check endpoint so it never touches Redis for throttle tracking.
  # This keeps /health fully dependency-free for ALB liveness checks.
  Rack::Attack.safelist('health check') do |req|
    req.path == '/health'
  end

  ### Throttle Spammy Clients ###

  # If any single client IP is making tons of requests, then they're
  # probably malicious or a poorly-configured scraper. Either way, they
  # don't deserve to hog all of the app server's CPU. Cut them off!
  #
  # Note: If you're serving assets through rack, those requests may be
  # counted by rack-attack and this throttle may be activated too
  # quickly. If so, enable the condition to exclude them from tracking.

  # Throttle all requests by IP (60rpm)
  #
  # Key: "rack::attack:#{Time.now.to_i/:period}:req/ip:#{req.ip}"

  throttle('req/ip', limit: ENV.fetch('RACK_ATTACK_LIMIT', '3000').to_i, period: 1.minute, &:ip)

  # Busca de endereço do "+" da conversa (#1702): cada chamada custa no Google; uma pessoa digitando não passa disso.
  throttle('conversa_canal_lugares/ip', limit: 60, period: 1.minute) do |req|
    req.ip if req.get? && req.path.include?('/conversa_canal/lugares')
  end

  # Ditado da resposta de e-mail (#1786): cada um é uma transcrição paga na IA da conta.
  throttle('conversa_canal_ditados/ip', limit: 20, period: 1.minute) do |req|
    req.ip if req.post? && req.path.include?('/conversa_canal/ditados')
  end

  # Traduzir mensagem: sem o Google, o e-mail novo (#1786) traduz pela IA da conta, uma chamada paga por pedido.
  throttle('conversa_canal_traducoes/ip', limit: 30, period: 1.minute) do |req|
    req.ip if req.post? && req.path.include?('/messages/') && req.path.end_with?('/translate')
  end

  # Pedido em uma frase da Prospecção (#2696): cada um é uma chamada paga na IA da conta. Contra defeito ou script, não
  # contra uso: uma pessoa escrevendo e conferindo não chega a isso.
  throttle('prospeccao_frase/ip', limit: 30, period: 1.minute) do |req|
    req.ip if req.post? && req.path.include?('/autonomia/prospecting/searches/interpret')
  end

  # Experimente da vitrine de ferramentas prontas (#2858): na FIPE, nas cidades e nos feriados cada clique chama a IA da
  # conta e faz até 6 consultas. Contra script, não contra uso: uma pessoa experimentando não chega a isso.
  throttle('ferramentas_prontas_experimente/ip', limit: 30, period: 1.minute) do |req|
    req.ip if req.post? && req.path.include?('/autonomia/ferramentas_prontas/experimentar')
  end

  # Abrir um modelo de e-mail (#1786) pode chamar a IA da conta para sugerir os campos. A prévia (miniatura) não chama.
  throttle('conversa_canal_modelos_de_email/ip', limit: 30, period: 1.minute) do |req|
    req.ip if req.get? && req.path.include?('/conversa_canal/modelos_de_email/') && !req.path.end_with?('/previa')
  end

  # Reagir e encaminhar (#1702) saem no WhatsApp do cliente: uma pessoa no painel não passa disso; script com token, sim.
  throttle('conversa_canal_acoes/ip', limit: 60, period: 1.minute) do |req|
    req.ip if req.post? && (req.path.include?('/conversa_canal/reacoes') || req.path.include?('/conversa_canal/encaminhamentos'))
  end

  # Conferir cupom (#3100): contra quem tenta adivinhar códigos. Por login: o token do painel (access-token) ou o da API
  # (api_access_token), guardado em hash. O uid não serve: é o e-mail, e quem mandasse o uid de outra pessoa gastaria a
  # cota dela antes da autenticação. Sem token o pedido não passa da autenticação e não conta. No balcão ninguém
  # confere 20 códigos num minuto nem 200 numa hora.
  fidelidade_conferir = lambda do |req|
    next unless req.post? && req.path.include?('/fidelidade/cupons/conferir')

    token = req.get_header('HTTP_ACCESS_TOKEN').presence || req.get_header('HTTP_API_ACCESS_TOKEN').presence
    Digest::SHA256.hexdigest(token) if token
  end
  throttle('fidelidade_conferir/minuto', limit: 20, period: 1.minute, &fidelidade_conferir)
  throttle('fidelidade_conferir/hora', limit: 200, period: 1.hour, &fidelidade_conferir)

  throttle('public_tracked_links/ip', limit: 60, period: 1.minute) do |req|
    req.ip if req.get? && req.path_without_extensions.start_with?('/l/')
  end

  # Avisos de clique das páginas (#1011): uma pessoa clica poucas vezes; volume acima disso é abuso.
  throttle('public_tracked_link_signals/ip', limit: 30, period: 1.minute) do |req|
    req.ip if req.post? && Ctwa::TrackedLink.signal_code_from_path(req.path).present?
  end

  # O header Origin não autentica (fora do navegador é forjável): com poucos IPs daria para
  # inflar os cliques de um link e travar a inferência do CA-1.5. Limite por LINK, somado ao
  # teto diário do Public::TrackedLinkSignalsController.
  throttle('public_tracked_link_signals/code',
           limit: ENV.fetch('TRACKED_LINK_SIGNALS_PER_LINK_LIMIT', '120').to_i, period: 1.minute) do |req|
    Ctwa::TrackedLink.signal_code_from_path(req.path) if req.post?
  end

  # O teto diário do link vira alavanca de negação de serviço: quem tem o código (público no
  # JS da página) esgota o teto e derruba a atribuição do dia. Com o limite por (link, IP)
  # por dia, esgotar o teto exige muitos IPs. Uma pessoa real clica poucas vezes por dia.
  throttle('public_tracked_link_signals/code_ip',
           limit: ENV.fetch('TRACKED_LINK_SIGNALS_PER_LINK_IP_DAILY_LIMIT', '100').to_i, period: 1.day) do |req|
    code = Ctwa::TrackedLink.signal_code_from_path(req.path) if req.post?
    "#{code}:#{req.ip}" if code
  end

  throttle('public_google_conversions/ip', limit: 60, period: 1.minute) do |req|
    req.ip if req.get? && req.path.start_with?('/google_conversions/')
  end

  # Browser errors (#1841): a loop in a broken page must not flood the log.
  throttle('client_errors/ip', limit: 30, period: 1.minute) do |req|
    req.ip if req.post? && req.path_without_extensions.end_with?('/client_errors')
  end

  ###-----------------------------------------------###
  ###-----Authentication Related Throttling---------###
  ###-----------------------------------------------###

  ### Prevent Brute-Force Super Admin Login Attacks ###
  throttle('super_admin_login/ip', limit: 5, period: 5.minutes) do |req|
    req.ip if req.path_without_extensions == '/super_admin/sign_in' && req.post?
  end

  throttle('super_admin_login/email', limit: 5, period: 15.minutes) do |req|
    if req.path_without_extensions == '/super_admin/sign_in' && req.post?
      # NOTE: This line used to throw ArgumentError /rails/action_mailbox/sendgrid/inbound_emails : invalid byte sequence in UTF-8
      # Hence placed in the if block
      # ref: https://github.com/rack/rack-attack/issues/399
      email = req.params['email'].presence || ActionDispatch::Request.new(req.env).params['email'].presence
      email.to_s.downcase.gsub(/\s+/, '')
    end
  end

  # ### Prevent Brute-Force Login Attacks ###
  # Exclude MFA verification attempts from regular login throttling
  throttle('login/ip', limit: 5, period: 5.minutes) do |req|
    if req.path_without_extensions == '/auth/sign_in' && req.post? && req.params['mfa_token'].blank?
      # Skip if this is an MFA verification request
      req.ip
    end
  end

  throttle('login/email', limit: 10, period: 15.minutes) do |req|
    # Skip if this is an MFA verification request
    if req.path_without_extensions == '/auth/sign_in' && req.post? && req.params['mfa_token'].blank?
      # ref: https://github.com/rack/rack-attack/issues/399
      # NOTE: This line used to throw ArgumentError /rails/action_mailbox/sendgrid/inbound_emails : invalid byte sequence in UTF-8
      # Hence placed in the if block
      email = req.params['email'].presence || ActionDispatch::Request.new(req.env).params['email'].presence
      email.to_s.downcase.gsub(/\s+/, '')
    end
  end

  ## Reset password throttling
  throttle('reset_password/ip', limit: 5, period: 30.minutes) do |req|
    req.ip if req.path_without_extensions == '/auth/password' && req.post?
  end

  throttle('reset_password/email', limit: 5, period: 1.hour) do |req|
    if req.path_without_extensions == '/auth/password' && req.post?
      email = req.params['email'].presence || ActionDispatch::Request.new(req.env).params['email'].presence
      email.to_s.downcase.gsub(/\s+/, '')
    end
  end

  ## Resend confirmation throttling (unauthenticated)
  throttle('resend_confirmation/ip', limit: 5, period: 30.minutes) do |req|
    req.ip if req.path_without_extensions == '/resend_confirmation' && req.post?
  end

  throttle('resend_confirmation/email', limit: 5, period: 1.hour) do |req|
    if req.path_without_extensions == '/resend_confirmation' && req.post?
      email = req.params['email'].presence || ActionDispatch::Request.new(req.env).params['email'].presence
      email.to_s.downcase.gsub(/\s+/, '')
    end
  end

  ## Resend confirmation throttling (authenticated)
  throttle('resend_confirmation_auth/ip', limit: 5, period: 30.minutes) do |req|
    req.ip if req.path_without_extensions == '/api/v1/profile/resend_confirmation' && req.post?
  end

  ## MFA throttling - prevent brute force attacks
  throttle('mfa_verification/ip', limit: 5, period: 1.minute) do |req|
    if req.path_without_extensions == '/api/v1/profile/mfa'
      req.ip if req.delete? # Throttle disable attempts
    elsif req.path_without_extensions.match?(%r{/api/v1/profile/mfa/(verify|backup_codes)})
      req.ip if req.post? # Throttle verify and backup_codes attempts
    end
  end

  # Separate rate limiting for MFA verification attempts
  throttle('mfa_login/ip', limit: 10, period: 1.minute) do |req|
    req.ip if req.path_without_extensions == '/auth/sign_in' && req.post? && req.params['mfa_token'].present?
  end

  throttle('mfa_login/token', limit: 10, period: 1.minute) do |req|
    if req.path_without_extensions == '/auth/sign_in' && req.post?
      # Track by MFA token to prevent brute force on a specific token
      mfa_token = req.params['mfa_token'].presence
      (mfa_token.presence)
    end
  end

  ## Prevent Brute-Force Signup Attacks ###
  throttle('accounts/ip', limit: 5, period: 30.minutes) do |req|
    req.ip if req.path_without_extensions == '/api/v1/accounts' && req.post?
  end

  ## Client registration is open to anyone and each call stores a row ###
  throttle('oauth/register/ip', limit: ENV.fetch('RATE_LIMIT_OAUTH_REGISTRATION', '100').to_i, period: 1.hour) do |req|
    req.ip if req.path_without_extensions == '/oauth/register' && req.post?
  end

  ## MCP and token endpoints (#3089): a frequency limit against abuse, never a daily cap on the user ###
  # Per IP and client together: Claude and ChatGPT renew for all their users from the same servers (one client per
  # user via DCR), and a public client_id alone would let anyone use up the quota of an app (CIMD has one client).
  throttle('oauth/token/ip_client', limit: ENV.fetch('RATE_LIMIT_OAUTH_TOKEN', '60').to_i, period: 1.minute) do |req|
    "#{req.ip}:#{req.params['client_id']}" if req.path_without_extensions == '/oauth/token' && req.post?
  end

  # The consent API may fetch a client's metadata document (CIMD) from the internet
  throttle('oauth/authorization/ip', limit: ENV.fetch('RATE_LIMIT_OAUTH_AUTHORIZATION', '60').to_i, period: 1.minute) do |req|
    req.ip if req.path_without_extensions == '/api/v1/oauth/authorization'
  end

  throttle('mcp/token', limit: ENV.fetch('RATE_LIMIT_MCP', '300').to_i, period: 1.minute) do |req|
    Digest::SHA256.hexdigest(req.get_header('HTTP_AUTHORIZATION').to_s) if req.path_without_extensions == '/mcp'
  end

  ##-----------------------------------------------##

  ###-----------------------------------------------###
  ###-----------Widget API Throttling---------------###
  ###-----------------------------------------------###

  # Set ENABLE_RACK_ATTACK_WIDGET_API to false to disable all widget throttles (e.g. iframe embeds).
  # Each throttle also has its own ENABLE_*/RATE_LIMIT_* override.
  # TODO: Deprecate the blanket ENABLE_RACK_ATTACK_WIDGET_API switch after finding a better solution
  if ActiveModel::Type::Boolean.new.cast(ENV.fetch('ENABLE_RACK_ATTACK_WIDGET_API', true))
    ## Conversation creation, keyed on (IP, website_token) so widgets behind a shared NAT get separate buckets.
    if ActiveModel::Type::Boolean.new.cast(ENV.fetch('ENABLE_RACK_ATTACK_WIDGET_CONVERSATIONS', true))
      throttle('api/v1/widget/conversations',
               limit: ENV.fetch('RATE_LIMIT_WIDGET_CONVERSATIONS', '30').to_i,
               period: 1.minute) do |req|
        next unless req.path_without_extensions == '/api/v1/widget/conversations' && req.post?

        # ActionDispatch precedence (query wins) matches the controller, so a body token can't fork the bucket.
        token = ActionDispatch::Request.new(req.env).params['website_token'].presence
        "#{req.ip}:#{token}" if token
      end
    end

    ## Message creation, keyed the same way, to cap single-conversation floods.
    if ActiveModel::Type::Boolean.new.cast(ENV.fetch('ENABLE_RACK_ATTACK_WIDGET_MESSAGES', true))
      throttle('api/v1/widget/messages',
               limit: ENV.fetch('RATE_LIMIT_WIDGET_MESSAGES', '60').to_i,
               period: 1.minute) do |req|
        next unless req.path_without_extensions == '/api/v1/widget/messages' && req.post?

        token = ActionDispatch::Request.new(req.env).params['website_token'].presence
        "#{req.ip}:#{token}" if token
      end
    end

    ## Prevent Contact update Bombing in Widget API ###
    if ActiveModel::Type::Boolean.new.cast(ENV.fetch('ENABLE_RACK_ATTACK_WIDGET_CONTACTS', true))
      throttle('api/v1/widget/contact',
               limit: ENV.fetch('RATE_LIMIT_WIDGET_CONTACTS', '60').to_i,
               period: 1.hour) do |req|
        req.ip if req.path_without_extensions == '/api/v1/widget/contact' && (req.patch? || req.put?)
      end
    end

    ## Prevent Conversation Bombing through repeated widget loads
    if ActiveModel::Type::Boolean.new.cast(ENV.fetch('ENABLE_RACK_ATTACK_WIDGET_LOAD', true))
      throttle('widget?website_token={website_token}&cw_conversation={x-auth-token}',
               limit: ENV.fetch('RATE_LIMIT_WIDGET_LOAD', '200').to_i,
               period: 1.hour) do |req|
        req.ip if req.path_without_extensions == '/widget' && ActionDispatch::Request.new(req.env).params['cw_conversation'].blank?
      end
    end

    ## Prevent Transcript Bombing on Widget API ###
    if ActiveModel::Type::Boolean.new.cast(ENV.fetch('ENABLE_RACK_ATTACK_WIDGET_TRANSCRIPT', true))
      throttle('api/v1/widget/conversations/transcript',
               limit: ENV.fetch('RATE_LIMIT_WIDGET_TRANSCRIPT', '5').to_i,
               period: 1.hour) do |req|
        req.ip if req.path_without_extensions == '/api/v1/widget/conversations/transcript' && req.post?
      end
    end
  end

  ##-----------------------------------------------##

  ###-----------------------------------------------###
  ###----------Application API Throttling-----------###
  ###-----------------------------------------------###

  ## Prevent Abuse of Converstion Transcript APIs ###
  throttle('/api/v1/accounts/:account_id/conversations/:conversation_id/transcript',
           limit: ENV.fetch('RATE_LIMIT_CONVERSATION_TRANSCRIPT', '1000').to_i, period: 1.hour) do |req|
    match_data = %r{/api/v1/accounts/(?<account_id>\d+)/conversations/(?<conversation_id>\d+)/transcript}.match(req.path)
    match_data[:account_id] if match_data.present?
  end

  ## Prevent abuse of conversation delete API (per account)
  throttle('/api/v1/accounts/:account_id/conversations/:id DELETE',
           limit: ENV.fetch('RATE_LIMIT_CONVERSATION_DELETE', '60').to_i, period: 1.minute) do |req|
    next unless req.delete?

    match_data = %r{\A/api/v1/accounts/(?<account_id>\d+)/conversations/(?<id>\d+)/?\z}.match(req.path_without_extensions)
    match_data[:account_id] if match_data.present?
  end

  ## Prevent abuse of agent create APIs (per account, covers bulk_create)
  throttle('/api/v1/accounts/:account_id/agents POST',
           limit: ENV.fetch('RATE_LIMIT_AGENT_CREATE', '100').to_i, period: 1.day) do |req|
    next unless req.post?

    match_data = %r{\A/api/v1/accounts/(?<account_id>\d+)/agents(?:/bulk_create)?/?\z}.match(req.path_without_extensions)
    match_data[:account_id] if match_data.present?
  end

  ## Prevent abuse of agent delete API (per account)
  throttle('/api/v1/accounts/:account_id/agents/:id DELETE',
           limit: ENV.fetch('RATE_LIMIT_AGENT_DELETE', '50').to_i, period: 1.day) do |req|
    next unless req.delete?

    match_data = %r{\A/api/v1/accounts/(?<account_id>\d+)/agents/(?<id>\d+)/?\z}.match(req.path_without_extensions)
    match_data[:account_id] if match_data.present?
  end

  ## Prevent Abuse of attachment upload APIs ##
  throttle('/api/v1/accounts/:account_id/upload', limit: 60, period: 1.hour) do |req|
    match_data = %r{/api/v1/accounts/(?<account_id>\d+)/upload}.match(req.path)
    match_data[:account_id] if match_data.present?
  end

  ## Prevent abuse of contact search api
  throttle('/api/v1/accounts/:account_id/contacts/search', limit: ENV.fetch('RATE_LIMIT_CONTACT_SEARCH', '100').to_i, period: 1.minute) do |req|
    match_data = %r{/api/v1/accounts/(?<account_id>\d+)/contacts/search}.match(req.path)
    match_data[:account_id] if match_data.present?
  end

  reports_api_user_level_limit = ENV.fetch('RATE_LIMIT_REPORTS_API_USER_LEVEL', '100').to_i
  reports_drilldown_api_user_level_limit = ENV.fetch(
    'RATE_LIMIT_REPORTS_DRILLDOWN_API_USER_LEVEL',
    [(reports_api_user_level_limit / 10), 1].max
  ).to_i

  # Throttle drilldown requests by individual user (based on uid)
  throttle('/api/v2/accounts/:account_id/reports/drilldown/user',
           limit: reports_drilldown_api_user_level_limit, period: 1.minute) do |req|
    match_data = %r{\A/api/v2/accounts/(?<account_id>\d+)/reports/drilldown\z}.match(req.path_without_extensions)
    next unless match_data.present? && req.get?

    # Extract user identification (uid for web, api_access_token for API requests)
    user_uid = req.get_header('HTTP_UID')
    api_access_token = req.get_header('HTTP_API_ACCESS_TOKEN') || req.get_header('api_access_token')

    # Use uid if present, otherwise fallback to api_access_token for tracking
    user_identifier = user_uid.presence || api_access_token.presence

    "#{user_identifier}:#{match_data[:account_id]}" if user_identifier.present?
  end

  # Throttle by individual user (based on uid)
  throttle('/api/v2/accounts/:account_id/reports/user', limit: reports_api_user_level_limit, period: 1.minute) do |req|
    match_data = %r{/api/v2/accounts/(?<account_id>\d+)/reports}.match(req.path)
    # Extract user identification (uid for web, api_access_token for API requests)
    user_uid = req.get_header('HTTP_UID')
    api_access_token = req.get_header('HTTP_API_ACCESS_TOKEN') || req.get_header('api_access_token')

    # Use uid if present, otherwise fallback to api_access_token for tracking
    user_identifier = user_uid.presence || api_access_token.presence

    "#{user_identifier}:#{match_data[:account_id]}" if match_data.present? && user_identifier.present?
  end

  ## Prevent abuse of reports api at account level
  throttle('/api/v2/accounts/:account_id/reports', limit: ENV.fetch('RATE_LIMIT_REPORTS_API_ACCOUNT_LEVEL', '1000').to_i, period: 1.minute) do |req|
    match_data = %r{/api/v2/accounts/(?<account_id>\d+)/reports}.match(req.path)
    match_data[:account_id] if match_data.present?
  end

  ## Prevent increased use of conversations meta API per user
  throttle('/api/v1/accounts/:account_id/conversations/meta/user',
           limit: ENV.fetch('RATE_LIMIT_CONVERSATIONS_META', '30').to_i, period: 1.minute) do |req|
    match_data = %r{/api/v1/accounts/(?<account_id>\d+)/conversations/meta}.match(req.path)
    next unless match_data.present? && req.get?

    user_uid = req.get_header('HTTP_UID')
    api_access_token = req.get_header('HTTP_API_ACCESS_TOKEN') || req.get_header('api_access_token')
    user_identifier = user_uid.presence || api_access_token.presence

    "#{user_identifier}:#{match_data[:account_id]}" if user_identifier.present?
  end

  ## A Melhor resposta da Central (#977) chama o Jev e o custo é nosso: teto por pessoa e por conta. O serviço
  ## tem um segundo teto (Autonomia::CentralDeAjuda::LimiteDaBusca); este corta antes de chegar ao Rails.
  CENTRAL_BUSCA_INTELIGENTE_PATH = %w[central-de-ajuda busca_inteligente].freeze

  # Id da conta quando o pedido vai para a busca inteligente; nil nos outros. Conta GET e HEAD (o Rails atende HEAD
  # com a rota GET) e normaliza o caminho como o roteador faz (`//` vira `/`), para nenhuma grafia escapar do teto.
  # O caminho é comparado em pedaços, sem expressão regular.
  def self.central_busca_inteligente_account(req)
    return unless req.get? || req.head?

    partes = ActionDispatch::Journey::Router::Utils.normalize_path(req.path_without_extensions).split('/')
    partes[4] if partes.size == 7 && partes[1..3] == %w[api v1 accounts] && partes[5..] == CENTRAL_BUSCA_INTELIGENTE_PATH
  end

  # Quem entra por token de API é identificado pelo token: nesse caminho o `uid` não é conferido, e um `uid`
  # inventado a cada pedido abriria uma chave nova. Sem token, o `uid` é conferido pelo login da sessão.
  # Cada busca são até dois pedidos (Melhor resposta e alternativa, #985): os tetos são o dobro das buscas.
  throttle('/api/v1/accounts/:account_id/central-de-ajuda/busca_inteligente/user',
           limit: ENV.fetch('RATE_LIMIT_CENTRAL_BUSCA_INTELIGENTE', '60').to_i, period: 1.minute) do |req|
    account_id = central_busca_inteligente_account(req)
    next unless account_id

    api_access_token = req.get_header('HTTP_API_ACCESS_TOKEN') || req.get_header('api_access_token')
    user_identifier = api_access_token.presence || req.get_header('HTTP_UID').presence

    "#{user_identifier}:#{account_id}" if user_identifier.present?
  end

  # Teto da conta inteira: muitos agentes (ou tokens) na mesma conta não multiplicam o gasto sem limite.
  throttle('/api/v1/accounts/:account_id/central-de-ajuda/busca_inteligente/account',
           limit: ENV.fetch('RATE_LIMIT_CENTRAL_BUSCA_INTELIGENTE_ACCOUNT', '240').to_i, period: 1.minute) do |req|
    central_busca_inteligente_account(req)
  end

  ###-----------------------------------------------###
  ###-----------CRM Integration Token Throttle------###
  ###-----------------------------------------------###

  # Per-token rate limit for the CRM inbound API (plan §3.3, B-API2). Keyed on
  # the api_access_token header so a single integration token (n8n) can't hammer
  # the CRM endpoints. Every CRM endpoint (cards/pipelines/stages and the CRM
  # reports) is nested under /api/v1/accounts/:id/crm/, so this single prefix
  # covers the full token-reachable surface.
  CRM_TOKEN_THROTTLE_PATH = %r{\A/api/v1/accounts/\d+/crm/}.freeze

  throttle('crm/integration_token', limit: ENV.fetch('RATE_LIMIT_CRM_INTEGRATION_TOKEN', '300').to_i, period: 1.minute) do |req|
    if CRM_TOKEN_THROTTLE_PATH.match?(req.path)
      api_access_token = req.get_header('HTTP_API_ACCESS_TOKEN') || req.get_header('api_access_token')
      api_access_token.presence
    end
  end

  ###-----------------------------------------------###
  ###-----------Public Booking (CRM S6)-------------###
  ###-----------------------------------------------###

  # Public, unauthenticated booking surface (/public/api/v1/booking/:slug). Both
  # endpoints are prime abuse targets, so throttle per IP. The slug segment is
  # opaque, so we path-match the prefix + verb instead of an exact path.
  PUBLIC_BOOKING_PATH = %r{\A/public/api/v1/booking/}.freeze
  PUBLIC_BOOKING_SLOTS_PATH = %r{\A/public/api/v1/booking/[^/]+/slots\z}.freeze
  PUBLIC_BOOKING_CONFIRM_PATH = %r{\A/public/api/v1/booking/(?<slug>[^/]+)/confirm\z}.freeze
  # The bare slug create endpoint (POST .../booking/:slug, NOT /slots or /confirm).
  PUBLIC_BOOKING_CREATE_PATH = %r{\A/public/api/v1/booking/(?<slug>[^/]+)\z}.freeze

  # Booking attempts (POST to the slug) now trigger a REAL email, so they are the
  # most abusable surface. Tighten to ~10 PER HOUR per IP (was per-minute).
  throttle('public_booking/create_ip', limit: ENV.fetch('RATE_LIMIT_PUBLIC_BOOKING', '10').to_i, period: 1.hour) do |req|
    req.ip if req.post? && PUBLIC_BOOKING_CREATE_PATH.match?(req.path_without_extensions)
  end

  # NOTE: these throttles are PER IP only — we deliberately do NOT add per-slug
  # caps. Rack::Attack counts BEFORE any validation, so a per-slug quota could be
  # drained by anyone who knows the (public) slug using invalid payloads/tokens — an
  # attacker-triggerable denial of service that would lock legitimate bookers out of
  # a specific page. Per-IP limits bound each abuse source (the standard defense for
  # "email me a link" endpoints); distributed abuse is an upstream-infra concern.

  # Confirm endpoint (POST .../confirm) per IP (~20/hour): deters brute-forcing the
  # signed token (HMAC-signed + 30-min expiry, so already infeasible).
  throttle('public_booking/confirm_ip', limit: ENV.fetch('RATE_LIMIT_PUBLIC_BOOKING_CONFIRM', '20').to_i, period: 1.hour) do |req|
    req.ip if req.post? && PUBLIC_BOOKING_CONFIRM_PATH.match?(req.path_without_extensions)
  end

  # Slot lookups (GET .../slots) — cheaper but still rate-limited to deter scraping.
  throttle('public_booking/slots_ip', limit: ENV.fetch('RATE_LIMIT_PUBLIC_BOOKING_SLOTS', '60').to_i, period: 1.minute) do |req|
    req.ip if req.get? && PUBLIC_BOOKING_SLOTS_PATH.match?(req.path_without_extensions)
  end

  # Link por cliente do agendamento (#1190): /public/api/v2/invites/:code (GET) e .../:code/viewed (POST). O código
  # é a única autorização, então o limite por IP freia quem tenta adivinhar códigos. O caminho é normalizado como o
  # roteador faz (`//` vira `/`) e comparado em pedaços, sem expressão regular.
  PUBLIC_BOOKING_INVITES_PREFIX = '/public/api/v2/invites/'.freeze

  # Pedaços depois de /public/api/v2/invites/ (["<code>"] ou ["<code>", "viewed"]); vazio para outros caminhos.
  def self.public_booking_invite_segments(req)
    path = ActionDispatch::Journey::Router::Utils.normalize_path(req.path_without_extensions)
    return [] unless path.start_with?(PUBLIC_BOOKING_INVITES_PREFIX)

    path.delete_prefix(PUBLIC_BOOKING_INVITES_PREFIX).split('/')
  end

  throttle('public_booking_invites/show_ip', limit: ENV.fetch('RATE_LIMIT_PUBLIC_BOOKING_INVITES', '30').to_i, period: 1.minute) do |req|
    req.ip if (req.get? || req.head?) && public_booking_invite_segments(req).size == 1
  end

  throttle('public_booking_invites/viewed_ip', limit: ENV.fetch('RATE_LIMIT_PUBLIC_BOOKING_INVITES_VIEWED', '60').to_i,
                                               period: 1.hour) do |req|
    segments = public_booking_invite_segments(req)
    req.ip if req.post? && segments.size == 2 && segments.last == 'viewed'
  end

  # Gestão da reunião pelo link do convite (#1192): POST .../:code/confirm, cancel, reschedule e stop_notices. Mesma
  # comparação em pedaços, sem expressão regular.
  PUBLIC_BOOKING_INVITE_ACTIONS = %w[confirm cancel reschedule stop_notices].freeze

  throttle('public_booking_invites/manage_ip', limit: ENV.fetch('RATE_LIMIT_PUBLIC_BOOKING_INVITES_MANAGE', '30').to_i,
                                               period: 1.hour) do |req|
    segments = public_booking_invite_segments(req)
    req.ip if req.post? && segments.size == 2 && PUBLIC_BOOKING_INVITE_ACTIONS.include?(segments.last)
  end

  # "Meus seguros" (#4145): POST /meus-seguros/:publico/abrir e .../link_novo, e o PDF. Quem limita as respostas erradas é o link
  # (Carteira::MeusSeguros::Entrada); aqui, por IP, só o que nenhuma pessoa faz. O caminho é comparado em pedaços.
  MEUS_SEGUROS_PREFIX = '/meus-seguros/'.freeze

  throttle('meus_seguros/ip', limit: ENV.fetch('RATE_LIMIT_MEUS_SEGUROS', '60').to_i, period: 1.minute) do |req|
    path = ActionDispatch::Journey::Router::Utils.normalize_path(req.path_without_extensions)
    req.ip if path.start_with?(MEUS_SEGUROS_PREFIX) && path.delete_prefix(MEUS_SEGUROS_PREFIX).include?('/')
  end

  # Página pública v2 (#1189): /public/api/v2/booking/:slug (GET página, POST reserva), .../slots e .../next_slot
  # (GET), .../contact_request (POST) e /public/api/v2/ics/:token (GET). Mesmo método do convite: caminho normalizado
  # e comparado em pedaços, sem expressão regular.
  #
  # Por IP e, para reserva e pedido de contato, também por página (slug). O teto por página limita o estrago de um
  # ataque distribuído (muitos IPs) no CRM do cliente: no máximo N cards por hora/dia numa página. Contrapartida
  # aceita (a nota do v1 acima): quem conhece o slug pode esgotar o teto e travar a página até o período virar.
  PUBLIC_BOOKING_V2_PREFIX = '/public/api/v2/booking/'.freeze
  PUBLIC_BOOKING_V2_ICS_PREFIX = '/public/api/v2/ics/'.freeze
  PUBLIC_BOOKING_V2_SLOT_ACTIONS = %w[slots next_slot].freeze
  PUBLIC_BOOKING_V2_PAGE_BOOKINGS_PER_HOUR = ENV.fetch('RATE_LIMIT_PUBLIC_BOOKING_V2_PAGE_BOOKINGS_PER_HOUR', '40').to_i
  PUBLIC_BOOKING_V2_PAGE_CONTACT_REQUESTS_PER_DAY = ENV.fetch('RATE_LIMIT_PUBLIC_BOOKING_V2_PAGE_CONTACT_REQUESTS_PER_DAY', '20').to_i

  # Pedaços do caminho depois de `prefix` (["<slug>"], ["<slug>", "slots"]...); vazio para outros caminhos.
  def self.public_path_segments(req, prefix)
    path = ActionDispatch::Journey::Router::Utils.normalize_path(req.path_without_extensions)
    return [] unless path.start_with?(prefix)

    path.delete_prefix(prefix).split('/')
  end

  throttle('public_booking_v2/create_ip', limit: ENV.fetch('RATE_LIMIT_PUBLIC_BOOKING_V2', '10').to_i, period: 1.hour) do |req|
    req.ip if req.post? && public_path_segments(req, PUBLIC_BOOKING_V2_PREFIX).size == 1
  end

  throttle('public_booking_v2/contact_request_ip', limit: ENV.fetch('RATE_LIMIT_PUBLIC_BOOKING_V2_CONTACT', '10').to_i,
                                                   period: 1.hour) do |req|
    segments = public_path_segments(req, PUBLIC_BOOKING_V2_PREFIX)
    req.ip if req.post? && segments.size == 2 && segments.last == 'contact_request'
  end

  throttle('public_booking_v2/create_page', limit: PUBLIC_BOOKING_V2_PAGE_BOOKINGS_PER_HOUR, period: 1.hour) do |req|
    segments = public_path_segments(req, PUBLIC_BOOKING_V2_PREFIX)
    segments.first if req.post? && segments.size == 1
  end

  throttle('public_booking_v2/contact_request_page', limit: PUBLIC_BOOKING_V2_PAGE_CONTACT_REQUESTS_PER_DAY, period: 1.day) do |req|
    segments = public_path_segments(req, PUBLIC_BOOKING_V2_PREFIX)
    segments.first if req.post? && segments.size == 2 && segments.last == 'contact_request'
  end

  throttle('public_booking_v2/slots_ip', limit: ENV.fetch('RATE_LIMIT_PUBLIC_BOOKING_V2_SLOTS', '60').to_i, period: 1.minute) do |req|
    segments = public_path_segments(req, PUBLIC_BOOKING_V2_PREFIX)
    req.ip if (req.get? || req.head?) && segments.size == 2 && PUBLIC_BOOKING_V2_SLOT_ACTIONS.include?(segments.last)
  end

  throttle('public_booking_v2/show_ip', limit: ENV.fetch('RATE_LIMIT_PUBLIC_BOOKING_V2_SHOW', '60').to_i, period: 1.minute) do |req|
    get = req.get? || req.head?
    req.ip if get && (public_path_segments(req, PUBLIC_BOOKING_V2_PREFIX).size == 1 ||
                      public_path_segments(req, PUBLIC_BOOKING_V2_ICS_PREFIX).size == 1)
  end

  # Link curto e prévia do link (#1282). Mesmo método: caminho normalizado e comparado em pedaços, sem expressão regular.
  # - `/a/<conta>`, `/a/<conta>/<página>` e `/a/<conta>/<página>/<pessoa>` (GET, #1299; o formato antigo `/a/<página>`
  #   cabe nos mesmos tamanhos): o endereço curto é adivinhável, diferente do slug opaco de `/book`; o teto por IP (o
  #   mesmo do GET da página na API v2) freia quem varre nomes.
  # - `/book/<slug>/preview/<versão>.png` (GET): a imagem de prévia. Ela fica guardada e só é desenhada quando a marca
  #   muda, mas cada pedido ainda lê o arquivo: teto por IP.
  # - `.../crm/booking_pages/short_name` (GET, com login): "este nome está livre?". Desde o #1299 só olha as páginas
  #   da própria conta; os tetos por IP e por conta continuam, para a tela não virar consulta em massa.
  PUBLIC_BOOKING_SHORT_PREFIX = '/a/'.freeze
  PUBLIC_BOOKING_PAGE_PREFIX = '/book/'.freeze
  BOOKING_SHORT_NAME_CHECK_SUFFIX = '/crm/booking_pages/short_name'.freeze

  throttle('public_booking_short/show_ip', limit: ENV.fetch('RATE_LIMIT_PUBLIC_BOOKING_SHORT', '60').to_i, period: 1.minute) do |req|
    req.ip if (req.get? || req.head?) && public_path_segments(req, PUBLIC_BOOKING_SHORT_PREFIX).size.between?(1, 3)
  end

  throttle('public_booking_preview/image_ip', limit: ENV.fetch('RATE_LIMIT_PUBLIC_BOOKING_PREVIEW_IMAGE', '60').to_i,
                                              period: 1.minute) do |req|
    segments = public_path_segments(req, PUBLIC_BOOKING_PAGE_PREFIX)
    req.ip if (req.get? || req.head?) && segments.size == 3 && segments[1] == 'preview'
  end

  BOOKING_SHORT_NAME_CHECK_PREFIX = '/api/v1/accounts/'.freeze

  # Id da conta quando o pedido é a conferência de nome livre; nil para o resto.
  def self.booking_short_name_check_account(req)
    return unless req.get? || req.head?

    path = ActionDispatch::Journey::Router::Utils.normalize_path(req.path_without_extensions)
    return unless path.start_with?(BOOKING_SHORT_NAME_CHECK_PREFIX) && path.end_with?(BOOKING_SHORT_NAME_CHECK_SUFFIX)

    account = path.delete_prefix(BOOKING_SHORT_NAME_CHECK_PREFIX).delete_suffix(BOOKING_SHORT_NAME_CHECK_SUFFIX)
    account if account.to_i.to_s == account
  end

  throttle('booking_short_name/check_ip', limit: ENV.fetch('RATE_LIMIT_BOOKING_SHORT_NAME_CHECK', '30').to_i, period: 1.minute) do |req|
    req.ip if booking_short_name_check_account(req)
  end

  # Por conta também: trocar de IP não abre mais consultas para a mesma conta.
  BOOKING_SHORT_NAME_CHECK_ACCOUNT_LIMIT = ENV.fetch('RATE_LIMIT_BOOKING_SHORT_NAME_CHECK_ACCOUNT', '120').to_i

  throttle('booking_short_name/check_account', limit: BOOKING_SHORT_NAME_CHECK_ACCOUNT_LIMIT, period: 1.minute) do |req|
    booking_short_name_check_account(req)
  end

  # CRM calendar push webhooks (S7-B): public + unauthenticated. Generous per-IP cap
  # (providers batch from their own ranges) just to bound abuse — the handler only
  # verifies a secret and enqueues, never trusts the payload.
  CRM_CALENDAR_WEBHOOK_PATH = %r{\A/webhooks/crm_calendar/}.freeze
  throttle('crm_calendar_webhook/ip', limit: ENV.fetch('RATE_LIMIT_CRM_CALENDAR_WEBHOOK', '300').to_i, period: 1.minute) do |req|
    req.ip if req.post? && CRM_CALENDAR_WEBHOOK_PATH.match?(req.path_without_extensions)
  end

  # WhatsApp Híbrido (#1094): o motor manda poucos eventos por minuto; acima disto não é ele.
  WHATSAPP_HYBRID_WEBHOOK_PREFIX = '/webhooks/whatsapp_hybrid/'.freeze
  throttle('whatsapp_hybrid_webhook/ip', limit: ENV.fetch('RATE_LIMIT_WHATSAPP_HYBRID_WEBHOOK', '300').to_i, period: 1.minute) do |req|
    req.ip if req.post? && req.path_without_extensions.start_with?(WHATSAPP_HYBRID_WEBHOOK_PREFIX)
  end

  # Fork (upgrade 4.20.3, #3617): upstream #16810 limits POST conversations/filter to 1.000/min per user. Neutralized
  # like #16701 in 4.20.1 (docs/audit/2026-11-22-3120-neutralizacoes.md): the n8n robots read the conversations through
  # the API and would be cut. It also relied on `req.api_user_identifier`, which this initializer does not define.

  ## ----------------------------------------------- ##
end

# Throttled responder: emit a stable JSON envelope and an explicit Retry-After
# (seconds) computed from the throttle period. Applies to every throttle.
Rack::Attack.throttled_responder = lambda do |request|
  match_data = request.env['rack.attack.match_data'] || {}
  now = match_data[:epoch_time] || Time.now.to_i
  period = match_data[:period].to_i
  retry_after = period.positive? ? (period - (now % period)) : period

  headers = {
    'Content-Type' => 'application/json',
    'Retry-After' => retry_after.to_s
  }
  body = { error: { code: 'rate_limited', message: 'Too many requests. Retry later.' } }.to_json
  [429, headers, [body]]
end

# Log blocked events
ActiveSupport::Notifications.subscribe('throttle.rack_attack') do |_name, _start, _finish, _request_id, payload|
  req = payload[:request]

  user_uid = req.get_header('HTTP_UID')
  api_access_token = req.get_header('HTTP_API_ACCESS_TOKEN') || req.get_header('api_access_token')

  # Mask the token if present
  masked_api_token = api_access_token.present? ? "#{api_access_token[0..4]}...[REDACTED]" : nil

  # Use uid if present, otherwise fallback to masked api_access_token for tracking
  user_identifier = user_uid.presence || masked_api_token.presence || 'unknown_user'

  # Extract account ID if present
  account_match = %r{/accounts/(?<account_id>\d+)}.match(req.path)
  account_id = account_match ? account_match[:account_id] : 'unknown_account'

  Rails.logger.warn(
    "[Rack::Attack][Blocked] remote_ip: \"#{req.remote_ip}\", " \
    "path: \"#{req.path}\", " \
    "user_identifier: \"#{user_identifier}\", " \
    "account_id: \"#{account_id}\", " \
    "method: \"#{req.request_method}\", " \
    "user_agent: \"#{req.user_agent}\""
  )
end

Rack::Attack.enabled = Rails.env.production? ? ActiveModel::Type::Boolean.new.cast(ENV.fetch('ENABLE_RACK_ATTACK', true)) : false
