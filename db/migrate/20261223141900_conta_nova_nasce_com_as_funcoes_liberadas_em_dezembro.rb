require Rails.root.join('lib/feature_flag_rollout')

# Conta nova nasce com as 48 funções que o Rodrigo liberou para todas as contas em 23/12/2026. Liga só o padrão das
# contas novas (ACCOUNT_LEVEL_FEATURE_DEFAULTS): as contas existentes já foram ligadas pela Orquestração e não são
# tocadas. Mudar o features.yml não basta, porque o ConfigLoader do deploy roda com reconcile_only_new e preserva o
# `enabled` gravado. O número fixo do `Autonomia::AccountProvisioningDefaults` não muda: o padrão por nome vale por
# cima dele. O como está em lib/feature_flag_rollout.rb. Ficam de fora, por ainda não estarem prontas:
# `agente_seguro_garantia_akad`, `last_message_sort`, `captain_classifier` e `conversation_monitors`.
class ContaNovaNasceComAsFuncoesLiberadasEmDezembro < ActiveRecord::Migration[7.2]
  FEATURES = %w[
    branded_email_templates
    captain_integration
    captain_document_auto_sync
    whatsapp_manual_transfer
    whatsapp_embedded_signup_inbox_creation
    audit_log_ip_address
    whatsapp_templates_ai
    crm_assunto_na_etapa
    crm_ia_avalia_mensagem_equipe
    crm_numeros_equipe
    crm_ia_fatos_da_conversa
    crm_ia_assunto_encerrado
    crm_ia_fecha_card
    crm_ia_leitor_de_midia
    crm_numeros_origens
    campanhas_publico_por_conversa
    agente_ferramentas_delegadas
    agente_ferramenta_em_segundo_plano
    instagram_login_unico
    agente_material_primeiro
    agente_usa_o_trecho
    rag_busca_hibrida
    agente_ferramentas_prontas
    agente_ferramentas_prontas_consultas
    agente_ferramentas_prontas_vitrine
    agente_ferramentas_prontas_construtor
    agente_ferramentas_prontas_lote2
    agente_ferramentas_prontas_bases
    agente_ferramentas_prontas_premium
    agente_ferramentas_prontas_ip_proprio
    agente_modelos_seguro
    campaign_analytics
    company_enrichment
    stripe_integration
    auto_translate
    shopify_custom_apps
    captain_mcp_servers
    ligacoes_no_painel
    agente_de_voz
    rag_corte_formatos
    rag_site_todo
    cotacao_tela_nova
    voz_porta_oficial
    ligar_pelo_hibrido
    cotacao_oferta
    conectar_email_novo
    memoria_sob_demanda
    prospeccao_oferta
  ].freeze

  def up
    FEATURES.each { |feature| FeatureFlagRollout.padrao!(feature, true) }
    GlobalConfig.clear_cache
  end

  # Volta só o padrão das contas novas. Nenhuma conta é desligada.
  def down
    FEATURES.each { |feature| FeatureFlagRollout.padrao!(feature, false) }
    GlobalConfig.clear_cache
  end
end
