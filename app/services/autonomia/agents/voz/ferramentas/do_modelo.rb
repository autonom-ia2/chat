# #3642 PR 0: as ferramentas de cotação e emissão da Lia (as do deploy) e do contratado (as do modelo) ficam fora da
# ligação até os PRs 1 a 3, que as trazem com espera, entrega e instrução de voz; até lá a agente anota o pedido
# (Voz::Instrucao::MANTIDA). Ficam as de consulta que a instrução do modelo manda usar antes de cotar (CONSULTAS), as do
# dono (HTTP), a agenda e os cartões da página. Fora das listas (`schemas`, `schemas_do_apoio`), o nome chamado mesmo
# assim cai na recusa `unknown_tool`.
module Autonomia::Agents::Voz::Ferramentas::DoModelo
  # As do modelo que só leem, sem cotar nem emitir: as condições gerais na Lia e as coberturas dos planos na Universal (a
  # instrução dela manda responder o valor da cobertura por esta, nunca de memória).
  CONSULTAS = %w[consultar_condicoes_gerais coberturas_dos_planos].freeze

  module_function

  def na_ligacao(agent, tools)
    tools.reject { |tool| tool.native? && fora_da_ligacao(agent).include?(tool.slug) }
  end

  def fora_da_ligacao(agent)
    return [] unless agent.instrucao_mantida?

    Array(agent.ferramentas_da_base).map(&:to_s) - CONSULTAS
  end
end
