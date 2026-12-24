module Crm
  module FollowUps
    # ENTREGA DO RETORNO POR DATA (callback, automation_mode auto_send_message, source ai_callback).
    # Chamado pelo DueProcessor no vencimento. Espelha o AutoFollowupRunner, mas é ONE-SHOT (sem
    # cadência/budget/retry-de-toque) e com enquadramento de CALLBACK no composer.
    #
    # DECISÃO DE PRODUTO: NÃO discrimina humano×IA — se o funil configurou "mensagem", a automação
    # dispara independente de quem está atendendo. As únicas guardas são de SITUAÇÃO (composer:
    # encerramento/desistência → não envia, vira lembrete pro humano).
    #
    # Entrega por canal (decidido pelo MessagingWindow, que já trata WAHA como livre-sempre):
    #   - free_form  → a IA GERA a mensagem (WAHA sempre; WhatsApp oficial dentro da janela).
    #   - template   → a IA ESCOLHE o melhor template aprovado (TemplateCandidates); se nenhum servir
    #                  (index -1) ou a IA não quiser enviar → FALLBACK: lembrete na tela (popup).
    class CallbackRunner
      # Texto livre pelo WhatsApp API fora das 24h, depois do template (chat#1349).
      include Crm::FollowUps::HybridFreeForm
      include Crm::FollowUps::ContextoDoCliente
      # Lembrete de Atender (#1498): o mesmo envio, com o motivo e os fatos do card.
      include Crm::FollowUps::ServiceReminderContext
      # Pré-voo (#1624): composição gravada e modelo do tipo (retorno) antes do texto livre pelo Híbrido.
      include Crm::FollowUps::RetornoPorModelo

      Result = Struct.new(:status, :error, :retry_at, keyword_init: true) do
        def self.sent
          new(status: :sent)
        end

        def self.fallback(reason)
          new(status: :fallback, error: reason)
        end

        def self.failed(error, retry_at)
          new(status: :failed, error: error, retry_at: retry_at)
        end
      end

      RETRY_BACKOFF = 45.minutes
      # Após N falhas consecutivas (credencial quebrada / compose falhando), PARA de retransmitir
      # (cada tentativa é uma chamada de IA = custo) e cai para lembrete na tela. Espelha o budget do auto-followup.
      MAX_RETRIES = 3
      # Janela do cap MARKETING da Meta (131049): no máx. 1 template marketing por contato/24h.
      MARKETING_CAP_WINDOW = 24.hours

      def initialize(follow_up:, now: Time.current)
        @follow_up = follow_up
        @now = now
        @card = follow_up.card
      end

      # -> Result (:sent | :fallback | :failed)
      def perform
        skip_reason_before_compose = precondition_fallback_reason
        return Result.fallback(skip_reason_before_compose) if skip_reason_before_compose

        # Lembrete de Atender fora das 24h: o modelo aprovado do ponto único (Crm::FollowUps::EnvioForaDaJanela) vem
        # primeiro; sem ele e com o Híbrido pronto, segue abaixo para o texto livre (#1349).
        entrega_do_lembrete = entrega_do_lembrete_fora_da_janela
        return entrega_do_lembrete if entrega_do_lembrete

        # Fora das 24h o template vem primeiro; sem candidato nenhum e com o Híbrido pronto, vai ao texto livre.
        definir_modo_e_candidatos
        composition = composicao_gravada || compose
        # Nenhum modelo aprovado serve: o modelo do tipo (retorno) vem antes do texto livre pelo Híbrido (#1624).
        entrega = entrega_pelo_modelo_do_tipo(composition)
        return entrega if entrega

        composition = recompor_em_texto_livre(composition)

        return Result.fallback('closure') if closure?(composition)
        return Result.fallback(skip_reason) unless composable?(composition)

        # Só chega aqui quando a composição REALMENTE vai virar mensagem (should_send, confiança e,
        # em choose_template, candidato resolvido já passaram em composable?) — closure e no-send não
        # precisam de prova de citação. Mesma trava anti-alucinação do AutoFollowupRunner: uma citação
        # que não bate é falha de composição, cai no mesmo retry limitado de fail_or_fallback.
        verify_quote!(composition) unless service_reminder?

        prepare_send_metadata(composition)
        # Meta's 131049 MARKETING cap is per-recipient/24h. Defer (don't burn retry
        # budget) so the next due sweep re-runs the callback once the window clears.
        return Result.failed('marketing_cap', @now + MARKETING_CAP_WINDOW) if capped?

        deliver
      rescue Crm::Ai::ResponsesClient::Error, JSON::ParserError => e
        # Falha de composição é transitória → retry limitado; estourado o budget vira lembrete.
        fail_or_fallback(e.message)
      end

      private

      def deliver
        # Compõe de novo no próximo minuto, sem gastar tentativa: a ficha mudou de número enquanto a IA escrevia (#4161).
        return Result.failed(MUDOU_DE_NUMERO, @now + 1.minute) if mudou_de_numero_no_meio?

        send_result = Crm::FollowUps::MessageSender.new(follow_up: @follow_up).perform
        case send_result.status
        when :sent
          registrar_envio_fora_da_janela(send_result.message)
          Result.sent
        when :skipped then Result.sent
        when :opted_out then Result.fallback(send_result.error)
        else fail_or_fallback(send_result.error)
        end
      end

      # Retry com TETO: abaixo de MAX_RETRIES reagenda (DueProcessor mantém pending + bump due_at);
      # no teto desiste do envio e devolve :fallback (vira lembrete pro humano) — nunca retransmite IA infinito.
      def fail_or_fallback(error)
        meta = base_metadata
        attempts = meta['callback_retries'].to_i + 1
        meta['callback_retries'] = attempts
        @follow_up.update!(metadata: meta)
        return Result.fallback(fallback_reason(error, attempts)) if attempts >= MAX_RETRIES

        Result.failed(error, @now + RETRY_BACKOFF)
      end

      # Citação não conferida esgota o mesmo orçamento de tentativas de uma falha de rede, mas não
      # pode virar "send_failed" genérico: quem investigar depois precisa distinguir "a IA não provou
      # o que afirmou" de "a API caiu" (mesma distinção que Crm::FollowUps::AutoFollowupRunner faz).
      def fallback_reason(error, attempts)
        return "unverified_quote_#{attempts}" if error.to_s == 'unverified_quote'

        "send_failed_#{attempts}"
      end

      def compose
        client = Crm::Ai::ResponsesClient.new(
          credential: resolved_credential,
          feature: 'follow_up', account: @card.account, pipeline: @card.pipeline
        )
        contexto

        Crm::Ai::FollowUpComposer.new(
          card: @card,
          client: client,
          context: @context,
          mode: composer_mode,
          candidates: hybrid_free_form? ? [] : @candidates,
          purpose: service_reminder? ? :service : :callback,
          callback_context: composer_context,
          reasoning_effort: Crm::Ai::Config::CALLBACK_REASONING_EFFORT
        ).perform
      end

      # Mesma trava anti-invenção do AutoFollowupRunner (Crm::Ai::QuoteVerifier): open_loop_source
      # precisa existir literalmente em @context[:recent_messages]. @context é o mesmo montado em
      # #compose para a chamada à IA — reaproveitado aqui, sem nova consulta.
      def verify_quote!(composition)
        return if Crm::Ai::QuoteVerifier.new(quote: composition['open_loop_source'], messages: @context[:recent_messages]).verified?

        raise Crm::Ai::ResponsesClient::Error, 'unverified_quote'
      end

      # Fail closed: sem credencial vira transitório rescued (fail_or_fallback) e não
      # NoMethodError cru dentro do ResponsesClient (@credential[:api_key]).
      def resolved_credential
        credential = Crm::Ai::CredentialResolver.new(account: @card.account).resolve
        raise Crm::Ai::ResponsesClient::Error, 'missing_ai_credential' if credential.blank?

        credential
      end

      def closure?(composition)
        return false unless composition

        Crm::Ai::Config::BOOLEAN.cast(composition['closure_detected'])
      end

      def composable?(composition)
        return false unless composition
        return false unless Crm::Ai::Config::BOOLEAN.cast(composition['should_send'])
        return false if composition['confidence'].to_f < Crm::Ai::Config::FOLLOWUP_MIN_CONFIDENCE
        return resolved_candidate(composition).present? if @send_mode == :choose_template

        true
      end

      def skip_reason
        @send_mode == :choose_template ? (@motivo_do_modelo.presence || 'no_template') : 'not_composable'
      end

      # Escreve follow_up.metadata para o MessageSender pegar o ramo certo (idêntico ao AutoFollowupRunner).
      def prepare_send_metadata(composition)
        metadata = base_metadata
        clear_hybrid_free_form_metadata(metadata)
        if @send_mode == :free_form
          metadata['message_body'] = composition['message_body'].to_s.strip
          %w[whatsapp_api_message_template_id template_name template_language template_processed_params].each { |k| metadata.delete(k) }
        elsif hybrid_free_form?
          apply_hybrid_free_form_metadata(metadata, composition)
        else
          apply_template_metadata(metadata, composition)
        end
        @follow_up.update!(metadata: metadata)
      end

      def apply_template_metadata(metadata, composition)
        candidate = resolved_candidate(composition)
        metadata['message_body'] = composition['message_body'].to_s.strip.presence || Crm::FollowUps::CallbackScheduler::MESSAGE_PLACEHOLDER
        # Persist the chosen template's Meta category so the MARKETING-only 24h cap
        # can target it (api campaign templates carry no category → never capped).
        metadata['template_category'] = candidate[:category].to_s.downcase.presence
        assign_template_channel_metadata(metadata, candidate, composition)
      end

      def assign_template_channel_metadata(metadata, candidate, composition)
        if candidate[:kind].to_s == 'api'
          metadata['whatsapp_api_message_template_id'] = candidate[:id]
          %w[template_name template_language template_processed_params].each { |k| metadata.delete(k) }
        else
          metadata['template_name'] = candidate[:name].to_s
          metadata['template_language'] = candidate[:language].presence || 'pt_BR'
          # O dado real do card (#1336) vence o que a IA escreveu na mesma posição.
          metadata['template_processed_params'] = composition['template_variables'].to_h.transform_values(&:to_s).merge(candidate[:filled].to_h)
          metadata.delete('whatsapp_api_message_template_id')
        end
      end

      def resolved_candidate(composition)
        return @resolved_candidate if defined?(@resolved_candidate)

        index = composition.dig('chosen_template', 'index')
        @resolved_candidate = (@candidates[index] if index.is_a?(Integer) && index >= 0)
      end

      # MARKETING-only 24h/contact frequency cap (Meta 131049). Mirrors
      # AutoFollowupRunner: utility/api/free_form sends are never capped. Scans the
      # contact's prior MARKETING template sends across BOTH ai_followup and
      # ai_callback follow-ups (the cap is per-recipient, not per-source).
      def capped?
        return false unless marketing_template_send?

        last_contact_template_at.present? && last_contact_template_at > (@now - MARKETING_CAP_WINDOW)
      end

      def marketing_template_send?
        @send_mode == :choose_template && base_metadata['template_category'].to_s == 'marketing'
      end

      def last_contact_template_at
        contact_id = @follow_up.contact_id || @card.contact_id
        return nil if contact_id.blank?

        sent_ats = @card.account.crm_follow_ups
                        .where(contact_id: contact_id)
                        .where("metadata ->> 'source' IN (?)", Crm::FollowUps::MessageSender::AI_SOURCES)
                        .where("metadata ->> 'send_mode' = ?", 'template')
                        .where("metadata ->> 'template_category' = ?", 'marketing')
                        .pluck(Arel.sql("metadata ->> 'sent_at'"))
        sent_ats.filter_map { |value| parse_time(value) }.max
      end

      def parse_time(value)
        Time.zone.parse(value.to_s)
      rescue ArgumentError, TypeError
        nil
      end

      def template_candidates
        Crm::FollowUps::TemplateCandidates.new(conversation: @follow_up.conversation, card: @card).perform
      end

      def messaging_window
        @messaging_window ||= Crm::FollowUps::MessagingWindow.new(@follow_up.conversation, at: @now)
      end

      def base_metadata
        (@follow_up.metadata || {}).to_h.stringify_keys
      end
    end
  end
end
