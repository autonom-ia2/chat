# O orçamento de contexto (#3714): quantos tokens um texto ocupa no modelo, contados pelo tokenizador dele, sem rede e
# sem estimativa. Serve a quem precisa caber num teto (a instrução da voz no GPT-Live, Voz::CabeNoLive) ou dividir um
# teto entre partes.
#
# O tokenizador é o o200k_base, o dos modelos da OpenAI que usamos. No gpt-live-1.1 foi conferido token a token em
# 11/12/2026: instruções sintéticas de 16.384 tokens por esta conta passaram, e de 16.385 foram recusadas pelo teto dele,
# em prosa e em tabela de números. A gem (tiktoken_ruby) é o tiktoken-rs, com o vocabulário embutido; na imagem de
# produção ela é compilada num estágio próprio do docker/Dockerfile.
module Autonomia::Agents::OrcamentoDeContexto
  ENCODING = 'o200k_base'.freeze

  module_function

  def tokens(texto)
    contador.encode(texto.to_s).size
  end

  def cabe?(texto, teto)
    tokens(texto) <= teto
  end

  def contador
    @contador ||= Tiktoken.get_encoding(ENCODING)
  end
end
