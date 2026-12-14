require Rails.root.join('lib/feature_flag_rollout')

# #3614 — conta nova nasce com a tela nova de Canais de atendimento, que o Rodrigo decidiu em 10/12/2026 ligar na conta
# nova. Liga só o padrão das contas novas (ACCOUNT_LEVEL_FEATURE_DEFAULTS): as contas existentes não são tocadas aqui
# (a Orquestração liga depois do deploy). Mudar o features.yml não basta, porque o ConfigLoader do deploy roda com
# reconcile_only_new e preserva o `enabled` gravado. O como está em lib/feature_flag_rollout.rb.
class ContaNovaNasceComOsCanaisDeAtendimento < ActiveRecord::Migration[7.2]
  FEATURES = %w[canais_de_atendimento].freeze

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
