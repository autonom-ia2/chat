require Rails.root.join('lib/feature_flag_rollout')

# #3948 — conta nova nasce com as telas novas de conectar o Instagram (#3911) e o chat do site (#3910), decisão do
# Rodrigo em 16/12/2026. Liga só o padrão das contas novas (ACCOUNT_LEVEL_FEATURE_DEFAULTS): as contas existentes não são
# tocadas aqui (a Orquestração liga depois do deploy). Mudar o features.yml não basta, porque o ConfigLoader do deploy
# roda com reconcile_only_new e preserva o `enabled` gravado. O como está em lib/feature_flag_rollout.rb.
class ContaNovaNasceComAsTelasNovasDeConectar < ActiveRecord::Migration[7.2]
  FEATURES = %w[conectar_meta_novo conectar_site_novo].freeze

  def up
    FEATURES.each { |feature| FeatureFlagRollout.padrao!(feature, true) }
    GlobalConfig.clear_cache
  end

  # Volta só o padrão das contas novas. Nenhuma conta é desligada.
  # Rode ANTES de voltar para uma versão sem as flags (anterior ao #3939): com o padrão ligado, ela não cria conta nova.
  def down
    FEATURES.each { |feature| FeatureFlagRollout.padrao!(feature, false) }
    GlobalConfig.clear_cache
  end
end
