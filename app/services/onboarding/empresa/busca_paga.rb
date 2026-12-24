# A busca de empresa pelo nome (#4087), na BigDataCorp: a única parte paga da descoberta, até 3 empresas por busca. Só
# roda quando as fontes grátis não acharam nada, uma vez, sem repetir: precisa caber no tempo da pessoa esperando.
# Devolve CNPJs para conferir no cadastro grátis; nunca decide qual é a empresa.
class Onboarding::Empresa::BuscaPaga
  Research = Autonomia::Prospecting::Research
  # O teto cobre as duas chamadas: cortar no meio pagaria uma resposta que ninguém lê.
  TEMPO = 5
  TEMPO_DO_TOKEN = 1.5
  TEMPO_DA_CONSULTA = 3
  ATIVA = 'ATIVA'.freeze

  def self.disponivel?
    Research::BigDataCorpClient.configured?
  end

  def self.cnpjs(nome)
    cliente = Research::BigDataCorpClient.new(timeout: TEMPO_DA_CONSULTA, token_timeout: TEMPO_DO_TOKEN,
                                              max_provider_attempts: 1, max_token_attempts: 1)
    Research::BigDataCorpDiscovery.new(client: cliente).discover(name: nome).candidates.filter_map do |candidata|
      candidata.cnpj if candidata.status.upcase == ATIVA && tem_o_nome?(candidata, nome)
    end
  end

  def self.tem_o_nome?(candidata, nome)
    [candidata.trade_name, candidata.name].compact.any? { |oficial| Onboarding::Empresa::Nome.bate?(nome, oficial) }
  end
end
