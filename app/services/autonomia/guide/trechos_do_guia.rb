# #3570 — os trechos do Guia da Plataforma: um por fluxo `### `, e o fluxo maior que o teto do prompt em pedaços que
# cabem inteiros (`CorteDaBaseDoSistema`), cada um com o título e os CAMPOS_EM_TODO_TRECHO.
module Autonomia::Guide::TrechosDoGuia
  # Os campos do fluxo que o código lê do próprio trecho, e por isso vão em todo pedaço do fluxo longo: a tela do fluxo e
  # as que ele cobre (`FluxosDaTela`), o botão e o destaque (`Chat#resolve_navigation`) e o diagnóstico
  # (`Chat#diagnostic_context`). O gerador escreve cada um como item de lista (`- nav_target: ...`).
  CAMPOS_EM_TODO_TRECHO = %w[rota cobre nav_target highlight diagnostic].freeze
  MARCADOR_DO_CAMPO = '- '.freeze

  module_function

  # -> [{ text:, metadata: }], na ordem do arquivo.
  def de(texto)
    Autonomia::Agents::Knowledge::CorteDaBaseDoSistema.new(texto, fixa: method(:em_todo_trecho?)).trechos
  end

  # A linha é um dos CAMPOS_EM_TODO_TRECHO (`- rota: ...`)? Por igualdade do começo, nunca por padrão.
  def em_todo_trecho?(linha)
    CAMPOS_EM_TODO_TRECHO.any? { |campo| linha.start_with?("#{MARCADOR_DO_CAMPO}#{campo}:") }
  end
end
