# Sem transação, um `InstallationConfig` gravado no exemplo fica no banco para o resto da fatia da CI. Basta o código
# chamar `GlobalConfigService.load` sem a chave no banco (o Instagram faz isso com INSTAGRAM_API_VERSION) para o `load`
# gravá-la, e um spec seguinte que espera a tabela vazia (config_loader_spec) falha conforme o plano das fatias (#3996).
RSpec.configure do |config|
  config.around do |example|
    next example.run if self.class.use_transactional_tests

    configuration_ids = InstallationConfig.ids
    begin
      example.run
    ensure
      InstallationConfig.where.not(id: configuration_ids).destroy_all
      GlobalConfig.clear_cache
    end
  end
end
