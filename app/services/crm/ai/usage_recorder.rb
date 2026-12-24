module Crm
  module Ai
    # Grava 1 evento de consumo por chamada de IA, p/ o dashboard Gestão IA (Fase 3.2).
    # BEST-EFFORT: NUNCA levanta — telemetria não pode quebrar o fluxo de IA. Só metadados:
    # NUNCA prompt, instrução nem resposta.
    class UsageRecorder
      # `chave:` (#4085) é o `source` da credencial (`:hook`, a da conta; `:system`, a nossa). `buscas:` é quantas buscas
      # na internet a chamada fez: a OpenAI cobra cada uma, além dos tokens.
      def self.record(account:, feature:, model:, usage: {}, reasoning_effort: nil, latency_ms: nil, pipeline: nil,
                      agent: nil, chave: nil, buscas: 0)
        return if account.blank? || feature.blank? || model.blank?

        # #4082: antes de gravar, para o tempo da gravação não contar como tempo do trabalho de quem assina o aviso.
        terminou_em = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        tokens = extract_tokens(usage)
        event = Crm::AiUsageEvent.create!(
          account_id: id_of(account),
          pipeline_id: id_of(pipeline),
          agent_id: id_of(agent),
          feature: feature.to_s,
          model: model.to_s,
          reasoning_effort: reasoning_effort.presence&.to_s,
          input_tokens: tokens[:input],
          cached_tokens: tokens[:cached],
          cache_write_tokens: tokens[:cache_write],
          output_tokens: tokens[:output],
          cost_estimate: custo_total(model, tokens, usage, buscas),
          chave: chave_de(model, chave),
          latency_ms: latency_ms,
          created_at: Time.current
        )
        notify(event, tokens, terminou_em)
        event
      rescue StandardError => e
        Rails.logger.warn("[crm][ai][usage] record failed feature=#{feature} model=#{model}: #{e.class}: #{e.message}")
        nil
      end

      CHAVES = { 'hook' => Crm::AiUsageEvent::CHAVE_DA_CONTA, 'system' => Crm::AiUsageEvent::CHAVE_DA_PLATAFORMA }.freeze

      def self.chave_de(model, origem)
        return Crm::AiUsageEvent::CHAVE_DA_PLATAFORMA if model.to_s.start_with?(Crm::AiUsageEvent::JEV)

        CHAVES[origem.to_s]
      end

      def self.custo_total(model, tokens, usage, buscas)
        cost_for(model, tokens, usage) + Pricing.custo_das_buscas(buscas)
      end

      # A voz (#3530) tem tarifa por tipo de token e por minuto: a PricingDaVoz lê o usage inteiro.
      def self.cost_for(model, tokens, usage = {})
        return PricingDaVoz.cost(model: model, usage: usage) if PricingDaVoz.cobra?(model)

        Pricing.cost(model: model, input_tokens: tokens[:input], cached_tokens: tokens[:cached],
                     cache_write_tokens: tokens[:cache_write], output_tokens: tokens[:output])
      end

      EVENT_NAME = 'crm.ai_usage'.freeze

      # Quem precisa somar o custo de UM trabalho (o registro de um pedido ao Guia, #861) assina este
      # evento enquanto o trabalho roda. A tabela continua sendo a fonte da Gestão IA; isto é só aviso.
      def self.notify(event, tokens, terminou_em = Process.clock_gettime(Process::CLOCK_MONOTONIC))
        ActiveSupport::Notifications.instrument(
          EVENT_NAME,
          event_id: event.id, feature: event.feature, model: event.model, effort: event.reasoning_effort,
          tokens: { in: tokens[:input], cached: tokens[:cached], out: tokens[:output] },
          cost: event.cost_estimate.to_f, latency_ms: event.latency_ms, terminou_em: terminou_em
        )
      end

      def self.id_of(value)
        return nil if value.blank?

        value.respond_to?(:id) ? value.id : value
      end

      # Aceita o usage da Responses API (input_tokens/output_tokens/input_tokens_details.{cached_tokens,
      # cache_write_tokens}) e o shape de chat (prompt_tokens/completion_tokens/prompt_tokens_details).
      # String/symbol keys. `cache_write_tokens` só existe na família 5.6; ausente vira 0.
      def self.extract_tokens(usage)
        u = (usage || {}).to_h.transform_keys(&:to_s)
        # `input_token_details` (sem o "s") é o shape da Realtime (#3530).
        details = u.values_at('input_tokens_details', 'prompt_tokens_details', 'input_token_details').compact.first
        details = (details || {}).to_h.transform_keys(&:to_s)
        {
          input: (u['input_tokens'] || u['prompt_tokens']).to_i,
          output: (u['output_tokens'] || u['completion_tokens']).to_i,
          cached: details['cached_tokens'].to_i,
          cache_write: details['cache_write_tokens'].to_i
        }
      end
    end
  end
end
