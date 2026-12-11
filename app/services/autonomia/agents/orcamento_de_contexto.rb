# O orçamento de contexto (#3714): quantos tokens um texto ocupa no modelo, contados pelo tokenizador dele, sem rede e
# sem estimativa. Serve a quem precisa caber num teto (a instrução da voz no GPT-Live, Voz::CabeNoLive) ou dividir um
# teto entre partes.
#
# O tokenizador é o o200k_base, o dos modelos da OpenAI que usamos. No gpt-live-1.1 foi conferido token a token em
# 11/12/2026: instruções sintéticas de 16.384 tokens por esta conta passaram, e de 16.385 foram recusadas pelo teto dele,
# em prosa e em tabela de números. A gem (tiktoken_ruby) é o tiktoken-rs, com o vocabulário embutido; na imagem de
# produção ela é compilada num estágio próprio do docker/Dockerfile.
#
# O vocabulário custa ~50 MB de memória ao processo que o carrega (medido em 11/12/2026 no Ruby 3.4; o job
# imagem-tiktoken.yml mede no Linux da imagem). Por isso ele só carrega aqui, no primeiro uso: o Gemfile não requer a
# gem, e o web e o worker, que não contam, não pagam essa memória. Hoje só a ponte de voz conta.
module Autonomia::Agents::OrcamentoDeContexto
  ENCODING = 'o200k_base'.freeze
  # Uma frase de contagem conhecida (10 tokens no o200k_base, a mesma da OpenAI): conferida na carga e no registro de
  # cada ligação do GPT-Live, para a produção mostrar que a contagem é a certa sem abrir console.
  CONFERENCIA = 'Olá, tudo bem? Você atende por telefone.'.freeze
  STATUS_DO_PROCESSO = '/proc/self/status'.freeze

  module_function

  def tokens(texto)
    contador.encode(texto.to_s).size
  end

  def cabe?(texto, teto)
    tokens(texto) <= teto
  end

  def conferencia
    tokens(CONFERENCIA)
  end

  def contador
    @contador ||= carregar
  end

  # A carga fica no log, com a memória do processo antes e depois (no Linux da produção): é como se confere, no
  # deploy, quanto o vocabulário custou e em qual processo.
  def carregar
    antes = memoria_mb
    require 'tiktoken_ruby'
    Tiktoken.get_encoding(ENCODING).tap do |encoding|
      Rails.logger.info("[orcamento_de_contexto] #{ENCODING} carregado pid=#{Process.pid} " \
                        "conferencia=#{encoding.encode(CONFERENCIA).size} memoria_mb=#{antes}->#{memoria_mb}")
    end
  end

  # A memória residente do processo (VmRSS), em MB. Fora do Linux, nil.
  def memoria_mb
    return unless File.exist?(STATUS_DO_PROCESSO)

    linha = File.foreach(STATUS_DO_PROCESSO).find { |item| item.start_with?('VmRSS:') }
    (linha.split[1].to_i / 1024.0).round(1) if linha
  end
end
