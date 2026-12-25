module Crm
  module Ai
    # Tabela de preço por modelo p/ ESTIMAR custo (USD por 1M tokens).
    #
    # Valores DEFAULT = preço de tabela "Standard" da OpenAI (developers.openai.com/api/docs/pricing,
    # Sol/Luna 5.6 e 6 consultados em 2026-09-29; gpt-6.1-sol em 2026-09-30). Modelos novos/preços
    # alterados: ajustar aqui OU sem deploy
    # via ENV (1M tokens, "input,cached,output" com 4o campo OPCIONAL "cache_write"):
    #   CRM_AI_PRICE_GPT_5_4="2.5,0.25,15"
    #   CRM_AI_PRICE_GPT_6_LUNA="0.1,0.01,0.5,0.125"
    #   CRM_AI_PRICE_GPT_6_1_SOL="2.0,0.1,10.0,2.5"
    # A chave da ENV é o modelo em UPPER, com tudo que não for [A-Z0-9] virando "_".
    # Não cobre Batch (-50%), Flex/Priority, nem áudio/TTS — só os modelos de texto em uso no CRM.
    module Pricing
      # A busca na internet da Responses API: US$ 10 por mil, além dos tokens do que ela traz (mesma página, conferida em
      # 23/12/2026).
      BUSCA_NA_WEB = 0.01

      ZERO_RATE = { input: 0.0, cached: 0.0, output: 0.0 }.freeze

      # USD / 1M tokens. TRÊS tarifas de INPUT:
      #   input       = token novo, não cacheado
      #   cached      = LEITURA de cache (90% de desconto)
      #   cache_write = ESCRITA no cache. As famílias 5.6 e 6 cobram 1,25x o input; os modelos 5.4 não têm
      #                 tarifa própria e caem no `input` (preserva o comportamento histórico).
      # Família 5.6 (Sol/Terra/Luna) incluída para a página de gestão de IA precificar qualquer
      # modelo em uso: modelo AUSENTE daqui cai em ZERO_RATE e o custo é gravado como 0 SEM erro
      # (falha silenciosa). Terra tem a MESMA tarifa do gpt-5.4 — troca de geração sem custo extra.
      # gpt-6-sol fica na tabela PARA SEMPRE: as linhas históricas de uso gravadas com esse nome
      # precisam precificar retroativo sem cair em ZERO_RATE. gpt-6.1-sol = MESMAS tarifas, exceto
      # leitura de cache pela METADE (0.1 vs 0.2) — toda a economia da migração vem do cache hit.
      # gpt-6.2-sol (#3242) = MESMAS tarifas do 6.1-sol; o 6.1 fica pelas linhas históricas.
      DEFAULT_RATES = {
        'gpt-6.2-sol' => { input: 2.0, cached: 0.1, cache_write: 2.5, output: 10.0 },
        'gpt-6.1-sol' => { input: 2.0, cached: 0.1, cache_write: 2.5, output: 10.0 },
        'gpt-6-sol' => { input: 2.0, cached: 0.2, cache_write: 2.5, output: 10.0 },
        'gpt-6-luna' => { input: 0.1, cached: 0.01, cache_write: 0.125, output: 0.5 },
        'gpt-5.6-sol' => { input: 4.0, cached: 0.4, cache_write: 5.0, output: 20.0 },
        'gpt-5.6-terra' => { input: 2.5, cached: 0.25, cache_write: 3.125, output: 15.0 },
        'gpt-5.6-luna' => { input: 0.2, cached: 0.02, cache_write: 0.25, output: 1.2 },
        'gpt-5.4' => { input: 2.5, cached: 0.25, output: 15.0 },
        'gpt-5.4-mini' => { input: 0.75, cached: 0.075, output: 4.5 },
        'gpt-5.4-nano' => { input: 0.2, cached: 0.02, output: 1.25 },
        # Jev (Typesafe), usado pelo Decisor (#858). O custo é NOSSO, não do cliente. US$ 0,042 por 1M de
        # tokens de entrada e saída gratuita (docs.typesafe.ai/models, conferido no aceite da #764 em
        # 30/09/2026). A resposta do Jev traz `usage` com input_tokens/output_tokens. Sem tarifa de cache:
        # a leitura cacheada cobra o mesmo da entrada. O modelo vem de TYPESAFE_JEV_MODEL; trocou de versão,
        # acrescente a linha nova aqui (ou use CRM_AI_PRICE_JEV_<VERSAO>).
        'jev-1.13.0' => { input: 0.042, cached: 0.042, output: 0.0 }
      }.freeze

      def self.custo_das_buscas(quantas)
        quantas.to_i * BUSCA_NA_WEB
      end

      def self.rate(model)
        env = ENV.fetch("CRM_AI_PRICE_#{model.to_s.upcase.gsub(/[^A-Z0-9]/, '_')}", nil)
        if env.present?
          input, cached, output, cache_write = env.split(',').map { |v| v.to_s.strip.to_f }
          parsed = { input: input.to_f, cached: cached.to_f, output: output.to_f }
          # 4o campo OPCIONAL: sem ele a escrita em cache cai no `input` (formato antigo segue valendo).
          parsed[:cache_write] = cache_write if cache_write
          return parsed
        end
        DEFAULT_RATES[model.to_s] || ZERO_RATE
      end

      # Custo estimado em USD. input_tokens da Responses API JÁ inclui os cacheados E os escritos
      # em cache (confirmado por probe: input=4176 com cache_write=4173 na 1a chamada e
      # cached=4173 na 2a), então o billable a tarifa cheia = input - cached - cache_write.
      # Cada fatia cobra a SUA tarifa; sem `cache_write` na tabela, a escrita cai no `input`.
      def self.cost(model:, input_tokens: 0, cached_tokens: 0, output_tokens: 0, cache_write_tokens: 0)
        r = rate(model)
        cached = cached_tokens.to_i
        written = cache_write_tokens.to_i
        billable_input = [input_tokens.to_i - cached - written, 0].max
        write_rate = r[:cache_write] || r[:input]
        ((billable_input * r[:input]) + (cached * r[:cached]) +
          (written * write_rate) + (output_tokens.to_i * r[:output])) / 1_000_000.0
      end
    end
  end
end
