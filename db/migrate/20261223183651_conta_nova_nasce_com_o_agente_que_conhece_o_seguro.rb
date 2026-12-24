require Rails.root.join('lib/feature_flag_rollout')

# Conta nova nasce com `agente_conhece_seguro` (#4066): o Rodrigo decidiu em 23/12/2026 que ela vale para todas as contas do nicho
# seguros. Ela só mostra a opção em cada agente, que nasce desligada (Autonomia::Agents::OpcaoDoSeguro). Fora do nicho não faz nada
# (Carteira::Acesso), e por isso o padrão vale para qualquer conta nova. Só muda o padrão (ACCOUNT_LEVEL_FEATURE_DEFAULTS): as contas
# existentes são ligadas pela Orquestração e não são tocadas aqui. O features.yml sozinho não basta, porque o ConfigLoader do
# deploy preserva o `enabled` gravado (lib/feature_flag_rollout.rb).
class ContaNovaNasceComOAgenteQueConheceOSeguro < ActiveRecord::Migration[7.2]
  FEATURES = %w[agente_conhece_seguro].freeze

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
