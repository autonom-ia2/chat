require Rails.root.join('lib/feature_flag_rollout')

# Conta nova nasce com `meta_ads_venda_na_conversa` (#4010, "Vender na conversa"), que o Rodrigo liberou para todas as contas em
# 25/12/2026. Liga só o padrão das contas novas (ACCOUNT_LEVEL_FEATURE_DEFAULTS): as contas existentes são ligadas pela
# Orquestração e não são tocadas aqui. Mudar o features.yml não basta, porque o ConfigLoader do deploy roda com
# reconcile_only_new e preserva o `enabled` gravado. O como está em lib/feature_flag_rollout.rb.
# A flag é `chatwoot_internal`, e o Autonomia::AccountProvisioningDefaults só apaga as internas da coluna `feature_flags`.
# Esta mora na `feature_flags_ext_3`, em que ele não toca. A `meta_ads_comentarios_ia`, de que ela depende, já nasce ligada.
class ContaNovaNasceComAVendaNaConversa < ActiveRecord::Migration[7.2]
  FEATURES = %w[meta_ads_venda_na_conversa].freeze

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
