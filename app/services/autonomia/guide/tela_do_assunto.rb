# A tela em que a pessoa vê se uma ação do Guia foi feita, quando nem o banco responde (#4083). Sai do começo da rota da
# ação: o trecho mais longo que estiver na lista vence (`crm/meetings` antes de `crm`). Toda ação que não volta ou que depende do
# pedido (classes `confirma` e `depende` de `ClassesDasAcoes`) tem a sua: sem tela, o cartão mandaria olhar sem dizer onde.
module Autonomia::Guide::TelaDoAssunto
  TELAS = {
    'first_steps' => %w[primeiros_passos],
    'home' => %w[conversations conversa_canal bulk_actions autonomia/tarefas],
    'calls_dashboard_index' => %w[whatsapp_calls waha_calls],
    'contacts_dashboard_index' => %w[contacts crm/contacts actions],
    'contacts_imports_list' => %w[contact_imports],
    'contacts_campaign_imports' => %w[campaign_imports],
    'companies_dashboard_index' => %w[companies],
    'relationships_home' => %w[relacionamentos],
    'relacionamentos_trazer' => %w[relacionamentos/trazer],
    'settings_inbox_list' => %w[inboxes channels callbacks instagram email_oauth_apps waha_inboxes waha_member_connections whatsapp
                                whatsapp_hybrid_connections autonomia/inboxes autonomia/invite_connection],
    'campaigns_journey_index' => %w[campaigns campaign_journey whatsapp_api_campaigns email_campaigns],
    'campaigns_meta_ads_index' => %w[crm/meta_ads_connection crm/meta_ads_lead_forms crm/google_conversion_feed],
    'modelos_whatsapp_autorizacao' => %w[whatsapp_template_consent],
    'campaigns_tracked_links_index' => %w[ctwa_tracked_links],
    'seus_posts_index' => %w[seus_posts avisos_da_venda],
    'crm_kanban_index' => %w[crm],
    'crm_calendar_index' => %w[crm/meetings crm/follow_ups],
    'settings_booking' => %w[crm/booking_invites crm/booking_pages crm/booking_stats],
    'crm_integration_tokens_index' => %w[crm/integration_tokens],
    'crm_sla_index' => %w[sla_policies],
    'automacoes_lista' => %w[automation_rules autonomia/automacoes],
    'automacoes_aprovacoes' => %w[autonomia/decisoes],
    'autonomia_agents_index' => %w[autonomia captain agentes_do_post],
    'autonomia_insurance_connections' => %w[autonomia/insurance],
    'general_settings_index' => %w[conta],
    'agent_list' => %w[agents],
    'agent_bots' => %w[agent_bots],
    'settings_teams_list' => %w[teams],
    'labels_list' => %w[labels],
    'macros_wrapper' => %w[macros],
    'portals_index' => %w[portals],
    'security_settings_index' => %w[saml_settings],
    'settings_applications' => %w[integrations],
    'settings_integrations_webhook' => %w[webhooks],
    'settings_integrations_dashboard_apps' => %w[dashboard_apps],
    'settings_data_imports' => %w[data_imports]
  }.flat_map { |tela, assuntos| assuntos.map { |assunto| [assunto, tela] } }.to_h.freeze

  # A tela que pede algo além do id da conta.
  PARAMETROS = { 'portals_index' => { navigationPath: 'portals_articles_index' } }.freeze

  module_function

  # [rota do painel, parâmetros], ou nil.
  def de(acao)
    partes = acao.to_s.split.last.to_s.split('/')
    tela = TELAS[partes.first(2).join('/')] || TELAS[partes.first]
    [tela, PARAMETROS.fetch(tela, {})] if tela
  end
end
