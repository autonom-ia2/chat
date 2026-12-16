# Namespace do transporte chat2you -> máquina de adapters (repo autonomia-adapters).
# `http`: fala com o serviço real, que fala com o AGGER. `mock`: contrato sem sair da rede.
# Default é `mock` de propósito — só vira `http` no ambiente que tem INSURANCE_CONNECTOR_URL.
# `desligado` (#3958): nada fala com a plataforma nem recebe resposta de mentira. Quem chamar leva o erro `:config`.
module Autonomia::Insurance::Connector
  MODES = %w[mock http desligado].freeze

  def self.client
    case ENV.fetch('INSURANCE_CONNECTOR_MODE', 'mock')
    when 'http' then Http.new
    when 'mock' then Mock.new
    when 'desligado' then raise ::Autonomia::Insurance::Connector::Error.new(:config, 'conector desligado')
    else
      raise ::Autonomia::Insurance::Connector::Error.new(
        :config, "INSURANCE_CONNECTOR_MODE inválido (use: #{MODES.join(', ')})"
      )
    end
  end
end
