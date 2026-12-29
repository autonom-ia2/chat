# O relatório em JSON, dentro do teto da ferramenta (#3158). O que não cabe vem na parte seguinte (#4082): a lista (`linhas` do
# ranking, `pontos` da série) se divide, e juntas as partes são o relatório inteiro.
module Autonomia::Guide::Relatorio::Saida
  TETO = 24_000

  module_function

  def caber(relatorio, parte: nil)
    ::Autonomia::Guide::EmPartes.new(relatorio.deep_stringify_keys, teto: TETO).texto(parte)
  end
end
