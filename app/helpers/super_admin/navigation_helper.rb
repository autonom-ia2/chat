module SuperAdmin::NavigationHelper
  NAV_ICONS = {
    'accounts' => 'i-lucide-building-2',
    'users' => 'i-lucide-users',
    'prospecting_scoring_profiles' => 'i-lucide-target',
    'agent_bots' => 'i-lucide-bot',
    'platform_apps' => 'i-lucide-blocks',
    'platform_banners' => 'i-lucide-megaphone'
  }.freeze

  # Routed resources that are reached from other pages instead of the navigation.
  HIDDEN_RESOURCES = %w[dashboard access_tokens installation_configs].freeze

  # Always in the tab bar on small screens; on phones the others sit behind "More".
  PINNED_RESOURCES = %w[accounts users].freeze

  # Names short enough to sit under an icon in that tab bar.
  TAB_LABELS = {
    'agent_bots' => 'super_admin.navigation.tabs.agent_bots',
    'platform_apps' => 'super_admin.navigation.tabs.platform_apps',
    'platform_banners' => 'super_admin.navigation.tabs.platform_banners'
  }.freeze

  # Heading each feature's page sits under in the settings list. Pages not listed stay at the top.
  SETTINGS_GROUPS = {
    'super_admin.navigation.settings_groups.product' => %w[saml custom_branding captain],
    'super_admin.navigation.settings_groups.channels' => %w[email messenger instagram tiktok],
    'super_admin.navigation.settings_groups.authentication' => %w[google microsoft],
    'super_admin.navigation.settings_groups.integrations' => %w[stripe linear notion slack whatsapp_embedded shopify]
  }.freeze

  def settings_open?
    params[:controller].in? %w[super_admin/settings super_admin/app_configs super_admin/instagram_automations super_admin/precos_dos_agentes
                               super_admin/cobranca_do_mes]
  end

  def monitor_open?
    controller_name.in? %w[instance_statuses user_diagnostics insurance_measurements carteira_medidas]
  end

  def settings_pages
    @settings_pages ||= begin
      features = SuperAdmin::FeaturesHelper.available_features.select do |_feature, attrs|
        attrs['config_key'].present? && attrs['enabled']
      end

      pages = [['general', { 'config_key' => 'general', 'name' => t('super_admin.settings.pages.general'), 'icon' => 'i-lucide-sliders-horizontal' }]]
      if ChatwootApp.chatwoot_cloud?
        pages << ['internal', { 'config_key' => 'internal', 'name' => t('super_admin.settings.pages.internal'),
                                'description' => t('super_admin.settings.pages.internal_description'), 'icon' => 'i-lucide-lock-keyhole' }]
      end

      pages + features.to_a + [instagram_automation_page, precos_dos_agentes_page, cobranca_do_mes_page]
    end
  end

  # Fork: the Instagram automation page has its own controller, not an app config.
  def instagram_automation_page
    ['instagram_automation', { 'name' => t('super_admin.instagram_automation.title'), 'path' => super_admin_instagram_automation_path,
                               'icon' => 'i-lucide-instagram', 'controller' => 'instagram_automations' }]
  end

  # Fork (#3719, PR 5a): the agents' prices page has its own controller, not an app config.
  def precos_dos_agentes_page
    ['precos_dos_agentes', { 'name' => t('super_admin.precos_dos_agentes.title'), 'path' => super_admin_precos_dos_agentes_path,
                             'description' => t('super_admin.precos_dos_agentes.card_description'), 'icon' => 'i-lucide-badge-dollar-sign',
                             'controller' => 'precos_dos_agentes' }]
  end

  # Fork (#3719, PR 5b): who pays each agent in a month, with the CSV.
  def cobranca_do_mes_page
    ['cobranca_do_mes', { 'name' => t('super_admin.cobranca_do_mes.title'), 'path' => super_admin_cobranca_do_mes_path,
                          'description' => t('super_admin.cobranca_do_mes.card_description'), 'icon' => 'i-lucide-receipt',
                          'controller' => 'cobranca_do_mes' }]
  end

  def primary_nav_items
    instance = t('super_admin.navigation.groups.instance')
    [
      { label: t('super_admin.navigation.dashboard'), url: super_admin_root_path, icon: 'i-lucide-layout-dashboard',
        active: current_page?(super_admin_root_path), pinned: true },
      *resource_nav_items,
      { label: t('super_admin.navigation.settings'), url: super_admin_settings_path, icon: 'i-lucide-settings', active: settings_open?,
        pinned: true, group: instance },
      { label: t('super_admin.navigation.monitor'), url: super_admin_instance_status_path, icon: 'i-lucide-activity', active: monitor_open?,
        group: instance }
    ]
  end

  def settings_nav_items(current_config = nil)
    overview = { label: t('super_admin.navigation.overview'), url: super_admin_settings_path, icon: 'i-lucide-layout-grid',
                 active: controller_name == 'settings' }

    [overview] + settings_pages.map do |feature_key, attrs|
      group_key = SETTINGS_GROUPS.keys.find { |key| SETTINGS_GROUPS[key].include?(feature_key) }
      { label: attrs['name'], url: attrs['path'] || super_admin_app_config_path(config: attrs['config_key']), group: (t(group_key) if group_key),
        icon: attrs['icon'], active: attrs['path'] ? controller_name == attrs['controller'] : attrs['config_key'] == current_config }
    end
  end

  # Settings and Monitor swap the sidebar for their own links; nil on every other page.
  def section_nav
    if settings_open?
      current_config = params[:config] || 'general' if controller_name == 'app_configs'
      { label: t('super_admin.navigation.settings'), items: settings_nav_items(current_config) }
    elsif monitor_open?
      { label: t('super_admin.navigation.monitor'), items: monitor_nav_items }
    end
  end

  def monitor_nav_items
    [
      { label: t('super_admin.navigation.instance_health'), url: super_admin_instance_status_path, icon: 'i-lucide-heart-pulse',
        active: controller_name == 'instance_statuses' },
      { label: t('super_admin.navigation.user_diagnostics'), url: super_admin_user_diagnostics_path, icon: 'i-lucide-stethoscope',
        active: controller_name == 'user_diagnostics' },
      # Fork, Entrega 7 and E9 (#2902): quotes per broker and insurance portfolio use per account, counts only.
      { label: 'Quote Measurement', url: super_admin_insurance_measurement_path, icon: 'i-lucide-gauge',
        active: controller_name == 'insurance_measurements' },
      { label: 'Carteira de seguros', url: super_admin_carteira_medida_path, icon: 'i-lucide-briefcase',
        active: controller_name == 'carteira_medidas' },
      { label: t('super_admin.navigation.sidekiq_dashboard'), url: sidekiq_web_path, icon: 'i-lucide-layers', external: true }
    ]
  end

  def nav_resources
    Administrate::Namespace.new(namespace).resources_with_index_route.reject do |resource|
      HIDDEN_RESOURCES.include?(resource)
    end
  end

  # superadmin.js keeps the tab last opened on a page in this cookie, so the page renders with that tab open.
  # A aba pedida no link (`?aba=`, #3719 PR 5b) vale antes da guardada no cookie.
  def active_tab(tabs)
    pedida = params[:aba].to_s
    return pedida if tabs.any? { |tab| tab[:key] == pedida }

    path, key = cookies[:super_admin_tab].to_s.split('#', 2)
    path == request.path && tabs.any? { |tab| tab[:key] == key } ? key : tabs.first[:key]
  end

  private

  def resource_nav_items
    nav_resources.map do |resource|
      tab_label_key = TAB_LABELS[resource]
      label = resource == 'prospecting_scoring_profiles' ? 'Prospect' : display_resource_name(resource) # Fork
      { label: label, tab_label:
 (t(tab_label_key) if tab_label_key), url: resource_index_route(resource),
        icon: NAV_ICONS[resource], active: nav_link_state(resource) == :active,
        pinned: PINNED_RESOURCES.include?(resource), group: t('super_admin.navigation.groups.manage') }
    end
  end
end
