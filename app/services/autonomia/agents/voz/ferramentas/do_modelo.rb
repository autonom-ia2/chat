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

  # As ferramentas do agente que vão à ligação. A memória sob demanda (#3824 PR 3) vai, com o teto da voz
  # (HistoricoDoCliente::TETO_VOZ); na Lia, não: ela tem a ferramenta só no texto (decisão do Rodrigo em 13/12/2026).
  # Os seguros do cliente (#4030, #4147) vão na conversa em que o texto também os consulta: a do canal em que se sabe o número
  # de quem liga, na corretora que já guardou algum seguro.
  def na_ligacao(agent, tools, conversa = nil)
    fora = fora_da_ligacao(agent)
    fora += [Autonomia::Agents::Tools::Native::SegurosDoCliente::SLUG] unless Autonomia::Agents::Tools::Native::SegurosDoCliente.no_turno?(conversa)
    fora += [Autonomia::Agents::Tools::Native::ConsultarHistorico::SLUG] if agent.agent_type == 'insurance_quote'
    tools.reject { |tool| tool.native? && fora.include?(tool.slug) }
  end

  def fora_da_ligacao(agent)
    return [] unless agent.instrucao_mantida? && !Autonomia::Agents::Voz::Instrucao.voz?(agent)

    Array(agent.ferramentas_da_base).map(&:to_s) - CONSULTAS
  end
end
