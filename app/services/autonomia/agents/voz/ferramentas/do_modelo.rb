# #3642 PR 0: as ferramentas de cotação e emissão da Lia (as do deploy) e do contratado (as do modelo) ficam fora da
# ligação; até lá a agente anota o pedido (Voz::Instrucao::MANTIDA). Ficam as de consulta que a instrução do modelo manda
# usar antes de cotar (CONSULTAS), as do dono (HTTP), a agenda e os cartões da página. Fora das listas de Voz::Ferramentas
# (`schemas`, `schemas_do_apoio`), o nome chamado mesmo assim cai na recusa `unknown_tool`.
#
# O contratado com instrução de voz (Voz::Instrucao.voz?) fica com todas: ele atende só no GPT-Live, e o backend, com a
# instrução do WhatsApp inteira, cota e emite como no texto, com a espera de cada uma (EsperaDaFerramenta).
module Autonomia::Agents::Voz::Ferramentas::DoModelo
  # As do modelo que só leem, sem cotar nem emitir: as condições gerais na Lia e as coberturas dos planos na Universal (a
  # instrução dela manda responder o valor da cobertura por esta, nunca de memória).
  CONSULTAS = %w[consultar_condicoes_gerais coberturas_dos_planos].freeze

  module_function

  # As ferramentas do agente que vão à ligação. A memória sob demanda (#3824) entra na voz só no PR 3, com o teto de
  # 2 mil caracteres e a espera medida na ligação.
  def na_ligacao(agent, tools)
    fora = fora_da_ligacao(agent) + [Autonomia::Agents::Tools::Native::ConsultarHistorico::SLUG]
    tools.reject { |tool| tool.native? && fora.include?(tool.slug) }
  end

  def fora_da_ligacao(agent)
    return [] unless agent.instrucao_mantida? && !Autonomia::Agents::Voz::Instrucao.voz?(agent)

    Array(agent.ferramentas_da_base).map(&:to_s) - CONSULTAS
  end
end
