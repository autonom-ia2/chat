json.settings resource.settings
json.reporting_timezone ActiveSupport::TimeZone[resource.reporting_timezone].tzinfo.name if resource.reporting_timezone.present?
json.created_at resource.created_at
if resource.custom_attributes.present?
  json.custom_attributes do
    json.plan_name resource.custom_attributes['plan_name']
    json.subscribed_quantity resource.custom_attributes['subscribed_quantity']
    json.subscription_status resource.custom_attributes['subscription_status']
    json.subscription_ends_on resource.custom_attributes['subscription_ends_on']
    json.subscription_cancels_on resource.custom_attributes['subscription_cancels_on']
    json.billing_currency resource.billing_currency if resource.respond_to?(:billing_currency) && Enterprise::Billing::Currencies.enabled?
    json.website resource.custom_attributes['website'] if resource.custom_attributes['website'].present?
    json.industry resource.custom_attributes['industry'] if resource.custom_attributes['industry'].present?
    json.company_size resource.custom_attributes['company_size'] if resource.custom_attributes['company_size'].present?
    json.timezone resource.custom_attributes['timezone'] if resource.custom_attributes['timezone'].present?
    json.logo resource.custom_attributes['logo'] if resource.custom_attributes['logo'].present?
    json.referral_source resource.custom_attributes['referral_source'] if resource.custom_attributes['referral_source'].present?
    json.brand_info resource.custom_attributes['brand_info'] if resource.custom_attributes['brand_info'].present?
    json.onboarding_step resource.onboarding_step if resource.onboarding_step.present?
    if resource.custom_attributes['help_center_generation_id'].present?
      json.help_center_generation_id resource.custom_attributes['help_center_generation_id']
    end
    json.marked_for_deletion_at resource.custom_attributes['marked_for_deletion_at'] if resource.custom_attributes['marked_for_deletion_at'].present?
    if resource.custom_attributes['marked_for_deletion_reason'].present?
      json.marked_for_deletion_reason resource.custom_attributes['marked_for_deletion_reason']
    end
  end
end
json.domain @account.domain
features = @account.enabled_features
features.delete(Shopify::FeatureGate::ACCOUNT_FEATURE) unless Shopify::FeatureGate.enabled?(account: @account)
json.features features
json.id @account.id
json.locale @account.locale
json.name @account.name
json.support_email @account.support_email
json.status @account.status
json.autonomia_agents_enabled Autonomia::Agents::Config.enabled?(@account)
json.autonomia_prospecting_enabled Autonomia::Prospecting::Config.enabled?(@account)
json.autonomia_prospecting_oferta Autonomia::Prospecting::Config.oferta?(@account)
json.autonomia_insurance_enabled Autonomia::Insurance::Config.enabled?(@account)
# #3719 PR 3a (decisão 15): a oferta do Agente de Cotação aparece (quem administra, a tela confere) e a página dele abre
# (com o plano em pausa também, para o botão de voltar).
json.autonomia_insurance_oferta Autonomia::Insurance::Config.oferta?(@account)
json.autonomia_insurance_pagina Autonomia::Insurance::Config.pagina?(@account)
json.autonomia_insurance_bloqueada Autonomia::Insurance::Config.bloqueada?(@account)
# #3719 PR 4 (decisão 8): a pílula do item Cotação no menu ({ pilula, dias } ou nil), com a regra da faixa da página.
json.autonomia_insurance_menu Autonomia::Insurance::Menu.para(@account)
# #1433 (tema 13) — Fase 2 dos Agentes ligada na conta (piloto): a página "Criar agente" oferece o agente da equipe.
json.autonomia_agents_fase2 Autonomia::Agents::Config.enabled?(@account) && Autonomia::Agents::Fase2.ligada?(@account)
json.autonomia_pacote Autonomia::Segmentos::Pacotes.nome(@account)
# #2897 — a conta tem a carteira de seguros (conta corretora, Carteira::Acesso; sem chave desde a E9, #2902): a tela mostra a aba e o
# bloco Seguros.
json.carteira_seguros Carteira::Acesso.liberada?(@account)
# #1648 — aba "Agente de IA" por caixa e agentes de outro sistema na lista de Agentes (piloto 1, 16 e 18).
json.autonomia_agente_ia_por_caixa Autonomia::Agents::AgenteIaPorCaixa.ligada?(@account)
# Guia da Plataforma: gate EXATO do backend (Config.enabled? + credencial de IA resolvível) — o widget
# do guia só aparece quando o /autonomia/guide/chat de fato responderia. Best-effort: nunca quebra o
# payload da conta.
json.autonomia_guide_available(begin
  Autonomia::Guide::Seed.eligible?(@account)
rescue StandardError
  false
end)
json.cache_keys @account.cache_keys
# #3176 — as chaves de custom_attributes que são do sistema (WAHA, controle da Prospecção): o painel as esconde de toda
# tela. A lista é a do servidor (Relationships::ChavesInternas); o painel não tem cópia.
json.chaves_internas Relationships::ChavesInternas::LISTA
