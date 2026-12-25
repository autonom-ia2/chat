require Rails.root.join('lib/feature_flag_rollout')

# Conta nova nasce com `agente_sabe_de_onde_veio` (#4010 e #4012), que o Rodrigo liberou para todas as contas em 25/12/2026. Liga só o
# padrão das contas novas (ACCOUNT_LEVEL_FEATURE_DEFAULTS): as contas existentes são ligadas pela Orquestração e não são tocadas
# aqui. O molde e os porquês são os da ContaNovaNasceComAVendaNaConversa (20261225093000).
class ContaNovaNasceSabendoDeOndeAPessoaVeio < ActiveRecord::Migration[7.2]
  FEATURES = %w[agente_sabe_de_onde_veio].freeze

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
