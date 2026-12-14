class DashboardController < ActionController::Base
  include SwitchLocale
  include PortalHomeData

  GLOBAL_CONFIG_KEYS = %w[
    LOGO
    LOGO_DARK
    LOGO_THUMBNAIL
    MENU_ICON
    INSTALLATION_NAME
    WIDGET_BRAND_URL
    TERMS_URL
    BRAND_URL
    BRAND_NAME
    PRIVACY_URL
    DISPLAY_MANIFEST
    CREATE_NEW_ACCOUNT_FROM_DASHBOARD
    CHATWOOT_INBOX_TOKEN
    API_CHANNEL_NAME
    API_CHANNEL_THUMBNAIL
    CLOUD_ANALYTICS_TOKEN
    DIRECT_UPLOADS_ENABLED
    MAXIMUM_FILE_UPLOAD_SIZE
    HCAPTCHA_SITE_KEY
    LOGOUT_REDIRECT_LINK
    DISABLE_USER_PROFILE_UPDATE
    DISABLE_META_INBOX_CREATION
    DISABLE_META_MESSAGE_SENDING
    DEPLOYMENT_ENV
    INSTALLATION_PRICING_PLAN
    OAUTH_PROVIDER_ENABLED
    CAPTAIN_TOOLS_MANIFEST_ENABLED
    CAPTAIN_TOOLS_CATALOG_URL
  ].freeze

  before_action :redirect_to_autonomia_sso_if_needed, only: [:index]
  before_action :set_application_pack
  before_action :set_global_config
  before_action :set_dashboard_scripts
  around_action :switch_locale
  before_action :ensure_installation_onboarding, only: [:index]
  before_action :render_hc_if_custom_domain, only: [:index]
  before_action :ensure_html_format
  layout 'vueapp'

  def index; end

  private

  def redirect_to_autonomia_sso_if_needed
    return unless autonomia_sso_auto_redirect_enabled?
    return unless dashboard_path_for_autonomia_sso_redirect?
    return if valid_dashboard_session_cookie?

    redirect_to "/auth/autonomia?#{early_sso_redirect_query}"
  end

  def ensure_html_format
    render json: { error: 'Please use API routes instead of dashboard routes for JSON requests' }, status: :not_acceptable if request.format.json?
  end

  def set_global_config
    @global_config = GlobalConfig.get(*GLOBAL_CONFIG_KEYS).merge(app_config)
  end

  def set_dashboard_scripts
    @dashboard_scripts = sensitive_path? ? nil : GlobalConfig.get_value('DASHBOARD_SCRIPTS')
  end

  def ensure_installation_onboarding
    redirect_to '/installation/onboarding' if ::Redis::Alfred.get(::Redis::Alfred::CHATWOOT_INSTALLATION_ONBOARDING)
  end

  def render_hc_if_custom_domain
    domain = request.host
    return if domain == URI.parse(ENV.fetch('FRONTEND_URL', '')).host

    @portal = Portal.find_by(custom_domain: domain)
    return unless @portal

    @locale = @portal.default_locale
    request.variant = :documentation if @portal.layout == 'documentation'
    load_home_data
    render 'public/api/v1/portals/show', layout: 'portal', portal: @portal and return
  end

  def app_config
    {
      APP_VERSION: Chatwoot.config[:version],
      VAPID_PUBLIC_KEY: VapidService.public_key,
      ENABLE_ACCOUNT_SIGNUP: GlobalConfigService.load('ENABLE_ACCOUNT_SIGNUP', 'false'),
      FB_APP_ID: GlobalConfigService.load('FB_APP_ID', ''),
      # Fork (upgrade 4.20.1, #3120): Instagram keeps the fork login (#2406); the unified login app id
      # (Instagram::LoginConfiguration.app_id, #16645) stays inert.
      INSTAGRAM_APP_ID: GlobalConfigService.load('INSTAGRAM_APP_ID', ''),
      INSTAGRAM_TESTER_AUTOMATION_ENABLED: Instagram::Testers::Configuration.globally_enabled?.to_s,
      TIKTOK_APP_ID: GlobalConfigService.load('TIKTOK_APP_ID', ''),
      FACEBOOK_API_VERSION: GlobalConfigService.load('FACEBOOK_API_VERSION', 'v18.0'),
      WHATSAPP_APP_ID: GlobalConfigService.load('WHATSAPP_APP_ID', ''),
      WHATSAPP_CONFIGURATION_ID: GlobalConfigService.load('WHATSAPP_CONFIGURATION_ID', ''),
      CAMPAIGN_IMPORT_ENABLED: ActiveModel::Type::Boolean.new.cast(ENV.fetch('CAMPAIGN_IMPORT_ENABLED', false)).to_s,
      CAMPAIGN_JOURNEY_ENABLED: ActiveModel::Type::Boolean.new.cast(ENV.fetch('CAMPAIGN_JOURNEY_ENABLED', false)).to_s,
      WHATSAPP_API_CAMPAIGNS_ENABLED: ActiveModel::Type::Boolean.new.cast(ENV.fetch('WHATSAPP_API_CAMPAIGNS_ENABLED', false)).to_s,
      CRM_KANBAN_ENABLED: ActiveModel::Type::Boolean.new.cast(ENV.fetch('CRM_KANBAN_ENABLED', false)).to_s,
      CRM_COPILOT_ENABLED: ActiveModel::Type::Boolean.new.cast(ENV.fetch('CRM_COPILOT_ENABLED', false)).to_s,
      CRM_CALENDAR_MEETINGS_ENABLED: ActiveModel::Type::Boolean.new.cast(ENV.fetch('CRM_CALENDAR_MEETINGS_ENABLED', false)).to_s,
      CRM_AI_ENABLED: ActiveModel::Type::Boolean.new.cast(ENV.fetch('CRM_AI_ENABLED', false)).to_s,
      # Fuso da plataforma (#1568): o que o CRM usa quando a conta não tem fuso; a tela nunca cai no do navegador.
      CRM_DEFAULT_TIMEZONE: Crm::Timezone::Resolver.default_timezone,
      AUTONOMIA_AGENTS_ENABLED: ActiveModel::Type::Boolean.new.cast(ENV.fetch('AUTONOMIA_AGENTS_ENABLED', false)).to_s,
      INSURANCE_QUOTING_ENABLED: Autonomia::Insurance::Config.master_enabled?.to_s,
      BRAND_KITS_ENABLED: BrandKits::Config.enabled?.to_s,
      EMAIL_CAMPAIGN_ENABLED: ActiveModel::Type::Boolean.new.cast(ENV.fetch('EMAIL_CAMPAIGN_ENABLED', false)).to_s,
      # #3407: o endereço da nossa equipe no "Pedir ajuda" do WhatsApp por QR Code. Cada instalação põe o seu; vazio abre a Central.
      WHATSAPP_CONNECTION_HELP_EMAIL: ENV.fetch('WHATSAPP_CONNECTION_HELP_EMAIL', ''),
      # #3719 PR 3c: o WhatsApp de vendas da Hub2You no "Fale com a gente" da Cotação. Vazio: o e-mail acima.
      HUB2YOU_WHATSAPP_VENDAS: ENV.fetch('HUB2YOU_WHATSAPP_VENDAS', ''),
      SIDEBAR_BACKGROUND_COLOR: ENV['SIDEBAR_BACKGROUND_COLOR'].presence ||
        GlobalConfigService.load('SIDEBAR_BACKGROUND_COLOR', ''),
      IS_ENTERPRISE: ChatwootApp.enterprise?,
      IS_COMPANY_ENRICHMENT_ENABLED: ChatwootApp.enterprise? && GlobalConfigService.load('CONTEXT_DEV_API_KEY', nil).present?,
      AZURE_APP_ID: GlobalConfigService.load('AZURE_APP_ID', ''),
      GIT_SHA: GIT_HASH,
      ALLOWED_LOGIN_METHODS: allowed_login_methods,
      ACTIVE_PLATFORM_BANNERS: active_platform_banners,
      ACTIVE_FEATURE_ANNOUNCEMENTS: active_feature_announcements,
      MENU_HIGHLIGHTS: PlatformBanner.destaques_no_menu
    }
  end

  def active_platform_banners
    return [] unless ChatwootApp.chatwoot_cloud?

    PlatformBanner.active.da_faixa.order(created_at: :desc).as_json(only: %i[id banner_message banner_type updated_at])
  end

  # Fork (#3148): os anúncios de novidade valem também no nosso self-hosted. O super admin cadastra no Super Admin
  # (Platform Banners, tipo feature_announcement) e todos os usuários das contas da instalação veem no painel. Os avisos
  # comuns (active_platform_banners) seguem só na nuvem do Chatwoot.
  def active_feature_announcements
    PlatformBanner.active.feature_announcement.order(created_at: :desc).as_json(only: %i[id title banner_message video_url updated_at])
  end

  def allowed_login_methods
    methods = ['email']
    methods << 'google_oauth' if GlobalConfigService.load('ENABLE_GOOGLE_OAUTH_LOGIN', 'true').to_s != 'false'
    methods << 'saml' if ChatwootHub.pricing_plan != 'community' && GlobalConfigService.load('ENABLE_SAML_SSO_LOGIN', 'true').to_s != 'false'
    methods
  end

  def autonomia_sso_auto_redirect_enabled?
    ActiveModel::Type::Boolean.new.cast(ENV.fetch('AUTONOMIA_SSO_AUTO_REDIRECT', false))
  end

  def dashboard_path_for_autonomia_sso_redirect?
    return true if request.path == '/'
    return false unless request.path == '/app' || request.path.start_with?('/app/')

    request.path != '/app/login'
  end

  def valid_dashboard_session_cookie?
    auth_cookie = cookies['cw_d_session_info']
    return false if auth_cookie.blank?

    auth_data = JSON.parse(auth_cookie)
    return false if auth_data['access-token'].blank?
    return false if auth_data['client'].blank?
    return false if auth_data['uid'].blank?

    auth_data['expiry'].to_i > Time.current.to_i
  rescue JSON::ParserError, TypeError, ArgumentError
    false
  end

  def early_sso_redirect_query
    { return_to: safe_dashboard_return_to }.to_query
  end

  def safe_dashboard_return_to
    path = request.path == '/' ? '/app' : request.path
    return '/app' unless path == '/app' || path.start_with?('/app/')

    query = safe_query_string
    query.present? ? "#{path}?#{query}" : path
  end

  def safe_query_string
    return if request.query_string.blank?

    unsafe = Rack::Utils.parse_nested_query(request.query_string).any? do |key, value|
      key.to_s == 'return_to' && unsafe_redirect_value?(value)
    end
    return if unsafe

    request.query_string
  rescue Rack::QueryParser::InvalidParameterError, Rack::Utils::ParameterTypeError
    nil
  end

  def unsafe_redirect_value?(value)
    value = value.to_s
    value.match?(/\A[A-Za-z][A-Za-z0-9+\-.]*:/) || value.start_with?('//')
  end

  # The login app (v3) owns /app/login and /app/auth/*; every other screen is the dashboard. Matching
  # by prefix keeps /app/oauth/authorize (the OAuth consent, #3104) out of the login app, whose guard
  # sends anyone already signed in to /app.
  def set_application_pack
    @application_pack = login_app_path?(request.path) ? 'v3app' : 'dashboard'
  end

  def login_app_path?(path)
    path == '/app/login' || path.start_with?('/app/login/', '/app/auth/')
  end

  def sensitive_path?
    # dont load dashboard scripts on sensitive paths like password reset
    sensitive_paths = [edit_user_password_path, '/accept-invitation'].freeze

    # remove app prefix
    current_path = request.path.gsub(%r{^/app}, '')

    sensitive_paths.include?(current_path)
  end
end
