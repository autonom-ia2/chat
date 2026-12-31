module Crm
  module FollowUps
    # Per-touch executor for an AI auto-follow-up cadence. Invoked by DueProcessor
    # (inside follow_up.with_lock) ONLY for follow-ups whose metadata.source ==
    # 'ai_followup'. Never touches manual / reminder / stage-automation follow-ups.
    #
    # Each due time it: (1) re-checks the hard auto-stop gates (including the
    # per-card "spent" budget) and cancels the cadence if any fires; (2) decides the
    # send mode from the messaging window — INSIDE 24h => :free_form (the AI writes a
    # natural PT-BR body), OUTSIDE 24h => :choose_template (the AI picks the best
    # APPROVED template from Crm::FollowUps::TemplateCandidates and fills its vars). OUTSIDE 24h
    # in an Official inbox with WhatsApp Híbrido ready (chat#1349) the template still comes first; with no
    # candidate, or when the AI declines every one (and it is not a closure), a second composition in
    # free_form is made and the text leaves through WhatsApp API (metadata delivery_transport);
    # (3) composes via Crm::Ai::FollowUpComposer (the single brain: should_send +
    # closure detection + confidence), and applies the single gate; (4) enforces the
    # marketing-template frequency cap (1/24h/contact) by rescheduling the SAME touch
    # without consuming it; (5) writes the follow_up.metadata so the EXISTING
    # Crm::FollowUps::MessageSender does the right thing (session body vs chosen
    # template + native template vars); (6) sends via MessageSender (reusing the
    # entire session-vs-template path — no duplicated sending); and (7) on success
    # schedules touch+1 (quiet-hours-shifted) or completes the cadence at
    # max_touches. EVERY terminal outcome marks the card "spent" so the planner never
    # auto-replans it — only a manual reset re-arms a new cycle.
    #
    # Returns a Result; DueProcessor maps it onto the follow_up's final status and
    # calls finalize_follow_up. Idempotent: MessageSender skips when a
    # sent_message_id already exists, and the with_lock around #perform serializes
    # concurrent due-sweeps.
    class AutoFollowupRunner
      # Texto livre pelo WhatsApp API fora das 24h, depois do template (chat#1349).
      include Crm::FollowUps::HybridFreeForm
      include Crm::FollowUps::ContextoDoCliente
      # Texto livre em mensagem de voz para quem conversa por áudio (#3298).
      include Crm::FollowUps::VoiceDelivery

      # :sent        -> message delivered, follow_up should be marked done
      # :stopped     -> a hard auto-stop fired, cadence canceled, follow_up done
      # :skipped     -> terminal no-send this cycle (no open loop / low confidence);
      #                 follow_up done
      # :rescheduled -> this SAME touch was deferred (marketing cap); follow_up MUST
      #                 stay pending so the next due sweep re-runs it
      # :failed      -> TRANSIENT delivery/compose failure; follow_up MUST stay
      #                 pending with a bumped due_at (carries retry_at) so the next
      #                 due sweep re-runs the SAME touch
      # :failed_final-> retry budget exhausted; runner already finalized the cadence
      #                 (state inactive + siblings canceled); follow_up should be
      #                 marked done so the planner can eventually re-evaluate the card
      Result = Struct.new(:status, :follow_up, :error, :retry_at, keyword_init: true) do
        def self.sent(follow_up)
          new(status: :sent, follow_up: follow_up)
        end

        def self.stopped(follow_up)
          new(status: :stopped, follow_up: follow_up)
        end

        def self.skipped(follow_up)
          new(status: :skipped, follow_up: follow_up)
        end

        def self.rescheduled(follow_up)
          new(status: :rescheduled, follow_up: follow_up)
        end

        def self.failed(follow_up, error, retry_at)
          new(status: :failed, follow_up: follow_up, error: error, retry_at: retry_at)
        end

        def self.failed_final(follow_up, error)
          new(status: :failed_final, follow_up: follow_up, error: error)
        end
      end

      MARKETING_CAP_WINDOW = 24.hours
      # A transient compose/send failure retries the SAME touch after this backoff
      # instead of stranding the cadence overdue.
      RETRY_BACKOFF = 45.minutes
      # After this many CONSECUTIVE failures the cadence is finalized rather than
      # retried forever.
      MAX_RETRIES = 3
      CONTACT_DISABLED_REASON = 'contact_disabled'.freeze
      # Multifunil (#1147): o cliente falando de outro pedido adia a cadência deste card por um ciclo curto.
      OTHER_SUBJECT_WAIT = 6.hours

      def initialize(follow_up:, now: Time.current)
        @follow_up = follow_up
        @now = now
        @card = follow_up.card
      end

      def perform
        stop_reason = auto_stop_reason
        return stop_cadence(stop_reason) if stop_reason.present?

        outro = customer_replied_about_other_subject
        return postpone_for_other_subject(outro) if outro

        lembrete_ate = service_reminder_wait_until
        return postpone_for_service_reminder(lembrete_ate) if lembrete_ate

        return reschedule(compute_due(@now)) if outside_schedule?(@now)

        choose_delivery_mode
        composition = compose_with_hybrid_retry
        prepare_voice(composition)
        apply_current_composition(composition)
      rescue Crm::Ai::ResponsesClient::Error, JSON::ParserError => e
        # Compose failure is not a delivery failure: keep the cadence intact and
        # let the next due sweep retry. Routed through fail_touch so it shares the
        # same bounded-retry / finalize logic as a send failure.
        fail_touch(e.message)
      end

      private

      # Lock only the final database phase, not the slow AI call. This serializes
      # closing the card / editing the schedule against accepting this decision.
      # DueProcessor already holds the follow-up lock: follow-up -> card -> pipeline.
      def apply_current_composition(composition)
        @card.with_lock do
          @card.pipeline.with_lock do
            refreshed_result = recheck_after_composition
            next refreshed_result if refreshed_result

            revalidate_voice(composition)
            persist_decision(composition)
            apply_composition(composition)
          end
        end
      end

      # Re-read related rows after the slow AI call instead of using its snapshot.
      def recheck_after_composition
        @follow_up.reload
        return Result.new(status: :unchanged, follow_up: @follow_up) unless @follow_up.pending?

        @card = @follow_up.card.reload
        @config = nil
        @messaging_window = nil
        @now = execution_time
        stop_reason = auto_stop_reason
        return stop_cadence(stop_reason) if stop_reason.present?

        outro = customer_replied_about_other_subject
        return postpone_for_other_subject(outro) if outro
        return Result.rescheduled(@follow_up) unless Crm::Ai::Config.enabled? && config['enabled']
        return reschedule(compute_due(@now)) if outside_schedule?(@now)
        # A reminder's composition cannot become a customer message (or vice versa).
        # Also recompose if the official messaging window expired during the call.
        return reschedule(compute_due(@now + 1.minute)) if delivery_changed_during_composition?

        nil
      end

      def apply_composition(composition)
        # Single gate. Closure/satisfaction => stop the whole cadence; everything
        # else that fails the gate is a skip-safe no-send (still terminal => spent).
        return stop_closure if closure?(composition)

        no_send = no_send_reason(composition)
        return skip_or_wait_for_deadline(no_send, composition) if no_send.present?

        # Messages can arrive independently of the card lock. Check again at the
        # last decision point, after the audit write and before accepting an effect.
        return stop_cadence('replied') if customer_replied_since_scheduling?
        return create_reminder(composition) if reminder_mode?

        send_composition(composition)
      end

      def execution_time
        [@now, Time.current].max
      end

      def outside_schedule?(time)
        compute_due(time) > time
      end

      def persist_decision(composition)
        return if composition.blank?

        @follow_up.update!(metadata: without_delivery_format(base_metadata.merge(decision_audit(composition))))
      end

      def delivery_mode
        return :reminder if reminder_mode?

        messaging_window.can_send_session_message? ? :free_form : :choose_template
      end

      # Decide o modo da composição. Fora das 24h o template vem primeiro; sem candidato nenhum e com o
      # Híbrido pronto, vai direto ao texto livre (uma chamada só).
      def choose_delivery_mode
        @send_mode = delivery_mode
        @candidates = @send_mode == :choose_template ? template_candidates : []
        detect_hybrid_free_form
      end

      # Etiqueta do modo no histórico do toque e na timeline (o transporte vai em campo à parte).
      def send_mode_label
        composer_mode.to_s
      end

      # A janela pode ter mudado durante a chamada à IA (inclusive o Híbrido ter caído), ou a ficha ter trocado de número (#4161): recompor depois.
      def delivery_changed_during_composition?
        base_mode = hybrid_free_form? ? :choose_template : @send_mode
        return true if delivery_mode != base_mode || mudou_de_numero_no_meio?

        hybrid_free_form? && !messaging_window.hybrid_web_available?
      end

      def send_composition(composition)
        @follow_up.update!(automation_mode: :auto_send_message)
        prepare_send_metadata(composition)
        return reschedule_for_cap if capped?

        handle_send_result(Crm::FollowUps::MessageSender.new(follow_up: @follow_up, voice: voice_for_sender).perform)
      end

      def reminder_mode?
        config['mode'] == 'ai_reminder'
      end

      def reschedule(due_at)
        @follow_up.update!(due_at: due_at)
        merge_state!('next_due_at' => due_at.iso8601)
        Result.rescheduled(@follow_up)
      end

      def create_reminder(composition)
        @follow_up.update!(
          automation_mode: :reminder_only,
          title: I18n.t('crm.follow_up_reminder.ai_title', locale: @follow_up.account.locale, touch: touch),
          description: [composition['open_loop'], composition['message_body']].filter_map(&:presence).join("\n\n"),
          metadata: base_metadata.merge('action_mode' => 'ai_reminder')
        )
        record_touch!('reminded')
        reset_retries!
        schedule_next_touch
        Result.new(status: :reminded, follow_up: @follow_up)
      end

      # ---- (a) auto-stop re-checks --------------------------------------------

      # Returns a stopped_reason string when the cadence must hard-stop now, else nil.
      def auto_stop_reason
        return 'spent' if state['spent']
        return 'max_touches' if touch > max_touches
        return 'won_lost' unless @card.open?
        return Crm::FollowUps::MessageSender::GROUP_REASON if grupo_calado?

        consent_reason = consent_stop_reason
        return consent_reason if consent_reason
        return 'replied' if customer_replied_since_scheduling?

        nil
      end

      # Grupo do WhatsApp (#3337): a IA não escreve para o grupo. O modo lembrete continua, porque fala só com a equipe.
      def grupo_calado?
        !reminder_mode? && Crm::WhatsappGroupDetector.group_conversation?(@follow_up.conversation)
      end

      # Cliente pediu para sair (card) ou o contato foi excluído do follow-up de IA.
      # Recusa no card (pedido de parar), recusa gravada no contato (chat#737) ou contato excluído do follow-up de IA.
      def consent_stop_reason
        return 'opt_out' if state['opted_out'] || contact_opted_out?

        CONTACT_DISABLED_REASON if contact_followup_disabled?
      end

      def contact_followup_disabled?
        Crm::Ai::Config.contact_followup_disabled?(followup_contact, conversation: @follow_up.conversation)
      end

      # Lido do banco: roda de novo depois da chamada à IA, e a recusa pode ter chegado nesse meio tempo.
      def contact_opted_out?
        contact = followup_contact
        contact.present? && Contact.opted_out.exists?(id: contact.id)
      end

      def followup_contact
        @follow_up.conversation&.contact || @card.contact
      end

      # A newer inbound message than the last touch we sent (or, before the first
      # send, than when this follow-up was created) means the customer re-engaged — with THIS card only when
      # it is the conversation's current subject (multifunil, #1147): a reply about another request does not stop it.
      def customer_replied_since_scheduling?
        new_customer_reply.present? && ::Crm::Cards::CurrentSubject.card?(@card)
      end

      # The customer is talking about ANOTHER request of the same conversation: postpone this cadence, never stop it.
      def customer_replied_about_other_subject
        reply = new_customer_reply
        reply if reply && !::Crm::Cards::CurrentSubject.card?(@card)
      end

      def new_customer_reply
        conversation = @follow_up.conversation
        return if conversation.blank?

        # O cartão da ligação da API oficial (#3759) não é resposta escrita: a ligação tocando não para a cadência.
        # Nem a propaganda por lista de transmissão que ficou com a equipe (#4265).
        recebidas = ::Waha::ListaDeTransmissao.sem_as_da_equipe(
          ::Crm::Ai::Ligacoes.sem_cartoes(conversation.messages.sem_importadas.incoming)
        )
        last_incoming = recebidas.reorder(id: :desc).first
        baseline = reply_baseline_at
        return if last_incoming.blank? || baseline.blank? || last_incoming.created_at <= baseline

        # The reply about another request, once postponed for, stops counting. Compared by id: a serialized time
        # loses the microseconds and the same reply would look new forever.
        last_incoming if last_incoming.id > state['reply_seen_message_id'].to_i
      end

      def reply_baseline_at
        last_sent = state['last_sent_at'].presence
        (last_sent && parse_time(last_sent)) || @follow_up.created_at
      end

      # Prazo do próprio card (chat#1522, decisão do Rodrigo em 14/10/2026). Num funil de Atender, "não há o que enviar
      # agora" com o `expected_close_at` ainda no futuro (o cliente disse que paga no dia, por exemplo) não encerra a
      # cadência: o mesmo toque espera até 1 dia depois da data, no primeiro horário permitido, uma vez por card. A data
      # vem só do card, nunca da IA. Funil de Vender, card sem prazo, prazo vencido ou recusa que não é por mérito
      # (confiança baixa, sem modelo) seguem como antes.
      def skip_or_wait_for_deadline(reason, composition)
        wait_until = deadline_wait_until(reason, composition)
        return skip(reason) if wait_until.blank?

        merge_state!('deadline_wait_done' => true)
        log_activity('ai_followup_postponed', reason: 'deadline', next_due_at: wait_until.iso8601, touch: touch)
        reschedule(wait_until)
      end

      # Recusa por mérito (a IA não quis enviar), no funil de Atender, e ainda sem ter esperado neste card.
      def deadline_wait_allowed?(reason, composition)
        reason == 'no_open_loop' && !Crm::Ai::Config::BOOLEAN.cast(composition['should_send']) &&
          !Crm::Ai::Config::BOOLEAN.cast(state['deadline_wait_done']) && @card.pipeline&.kind == 'serve'
      end

      def deadline_wait_until(reason, composition)
        return unless deadline_wait_allowed?(reason, composition)

        deadline = @card.expected_close_at
        zone = ActiveSupport::TimeZone[resolved_timezone]
        # O dia é o do calendário em UTC (a tela do CRM grava "AAAA-MM-DD" como 00:00 UTC), comparado com o "hoje" do
        # contato: prazo de hoje ainda espera, só o de ontem para trás encerra. O dia seguinte começa no fuso do contato.
        return if deadline.blank? || deadline.utc.to_date < @now.in_time_zone(zone).to_date

        day_after = deadline.utc.to_date + 1
        compute_due(zone.local(day_after.year, day_after.month, day_after.day))
      end

      def postpone_for_other_subject(reply)
        next_due = compute_due(@now + OTHER_SUBJECT_WAIT)
        merge_state!('reply_seen_message_id' => reply.id)
        log_activity('ai_followup_postponed', reason: 'other_subject', next_due_at: next_due.iso8601, touch: touch)
        reschedule(next_due)
      end

      # Uma mensagem por vez por card (#1589): lembrete de Atender que saiu há pouco segura o toque por 24 h.
      def service_reminder_wait_until
        Crm::FollowUps::UmaMensagemPorVez.new(@card, now: @now).automatico_espera_ate
      end

      def postpone_for_service_reminder(until_at)
        next_due = compute_due(until_at)
        log_activity('ai_followup_postponed', reason: 'service_reminder', next_due_at: next_due.iso8601, touch: touch)
        reschedule(next_due)
      end

      # ---- (a)/(c) compose via the AI brain + single gate ----------------------

      # @send_mode is decided in #perform (free_form inside 24h, choose_template
      # outside) so the composer gets the right mode + candidate list.
      def compose
        credential = credential_resolver.resolve
        # Fail closed: a missing OpenAI credential becomes a rescued transient
        # (routed through fail_touch) instead of a NoMethodError inside
        # ResponsesClient (@credential[:api_key]) that would abort the sweep.
        raise Crm::Ai::ResponsesClient::Error, 'missing_ai_credential' if credential.blank?

        client = Crm::Ai::ResponsesClient.new(
          credential: credential,
          feature: 'follow_up', account: @card.account, pipeline: @card.pipeline
        )
        context = contexto(para: (@follow_up.conversation unless reminder_mode?))

        composition = Crm::Ai::FollowUpComposer.new(
          card: @card,
          client: client,
          context: context,
          mode: composer_mode,
          candidates: hybrid_free_form? ? [] : @candidates,
          # A régua de PRAZO do prompt manda comparar a idade da última fala do cliente com o
          # intervalo entre os toques. O intervalo mora aqui, no config do funil, e nunca era
          # enviado: o modelo tinha que adivinhar se o prazo já havia vencido.
          cadence: { interval_hours: interval_hours(touch), touch: touch, max_touches: max_touches },
          tone_instructions: config['tone_instructions'].to_s
        ).perform

        verify_quote!(composition, context)
        composition
      end

      # A regra anti-invenção do prompt manda a IA copiar um trecho LITERAL da conversa em
      # open_loop_source. Até aqui ninguém conferia — o campo nem era lido pelo runner. Regra sem
      # conferência não é regra: foi assim que "enviei o questionário para a análise da seguradora"
      # virou "conseguiu acessar o questionário" na mensagem enviada ao cliente.
      #
      # Citação que não bate é tratada como falha de composição, não como decisão de não enviar:
      # cai no retry limitado do fail_touch (o modelo pode acertar na próxima) em vez de virar
      # mensagem para o cliente ou queimar o toque.
      def verify_quote!(composition, context)
        return unless Crm::Ai::Config::BOOLEAN.cast(composition['should_send'])
        return if Crm::Ai::QuoteVerifier.new(quote: composition['open_loop_source'], messages: context[:recent_messages]).verified?

        raise Crm::Ai::ResponsesClient::Error, 'unverified_quote'
      end

      # The approved-template candidate set for this conversation inbox (native
      # MARKETING HSMs or Channel::Api campaign templates). Empty in free_form mode
      # and whenever the inbox has no eligible templates.
      def template_candidates
        Crm::FollowUps::TemplateCandidates.new(conversation: @follow_up.conversation, card: @card).perform
      end

      # Closure/satisfaction detected by the brain forces a hard stop of the whole
      # cadence (distinct from a plain skip): "Não enviado: conversa encerrada".
      def closure?(composition)
        return false unless composition

        Crm::Ai::Config::BOOLEAN.cast(composition['closure_detected'])
      end

      # Single gate: the AI must want to send AND be confident enough. In
      # choose_template mode it must ALSO have picked a resolvable candidate.
      def composable?(composition)
        return false unless composition
        return false unless Crm::Ai::Config::BOOLEAN.cast(composition['should_send'])
        return false if composition['confidence'].to_f < Crm::Ai::Config::FOLLOWUP_MIN_CONFIDENCE
        return resolved_candidate(composition).present? if @send_mode == :choose_template

        true
      end

      # Reúne os motivos de não-envio num lugar só, para o perform continuar linear.
      def no_send_reason(composition)
        return skip_reason(composition) unless composable?(composition)
        return 'status_notice_already_sent' if !reminder_mode? && repeated_status_notice?(composition)

        nil
      end

      # Quando a próxima ação é NOSSA (ou de um terceiro que já acionamos), a mensagem não cobra o
      # cliente: avisa o andamento. Esse aviso vale uma vez. Repetir "ainda estou aguardando" a cada
      # toque é ruído, e o modelo não tem como lembrar que já avisou — quem lembra é o card.
      def status_notice?(composition)
        composition['message_kind'].to_s == 'aviso_andamento'
      end

      def repeated_status_notice?(composition)
        status_notice?(composition) && Crm::Ai::Config::BOOLEAN.cast(state['status_notice_sent'])
      end

      # Distinguishes the terminal skip reason for the drawer/timeline. closure is
      # handled separately (stop_closure); here we only reach a non-closure skip.
      def skip_reason(composition)
        # Recusa por mérito (nothing_to_send) não é falta de template: é "não há o que enviar agora".
        return 'no_template' if @send_mode == :choose_template && resolved_candidate(composition).blank? &&
                                composition['decline_reason'].to_s != 'nothing_to_send'

        'no_open_loop'
      end

      # ---- (b)+(d) metadata for MessageSender ----------------------------------

      # Writes follow_up.metadata so the EXISTING MessageSender takes the branch we
      # already decided in @send_mode (it independently re-checks the window at send
      # time, and our mode mirrors that same MessagingWindow check).
      # Auditoria da decisão: sem isto não dá para responder depois "por que essa mensagem saiu?".
      # O que ficava gravado era só o texto enviado e o resultado do envio — nada do raciocínio.
      def decision_audit(composition)
        {
          'next_action_owner' => composition['next_action_owner'].to_s,
          'message_kind' => composition['message_kind'].to_s,
          'open_loop' => composition['open_loop'].to_s,
          'open_loop_source' => composition['open_loop_source'].to_s,
          'confidence' => composition['confidence'].to_f,
          'decline_reason' => composition['decline_reason'].to_s
        }
      end

      def prepare_send_metadata(composition)
        metadata = without_delivery_format(base_metadata.merge(decision_audit(composition)))
        clear_hybrid_free_form_metadata(metadata)
        if @send_mode == :free_form
          metadata['message_body'] = composition['message_body'].to_s.strip
          metadata.merge!(delivery_format_metadata)
          metadata.delete('whatsapp_api_message_template_id')
          metadata.delete('template_name')
          metadata.delete('template_language')
          metadata.delete('template_processed_params')
        elsif hybrid_free_form?
          apply_hybrid_free_form_metadata(metadata, composition)
        else
          apply_template_metadata(metadata, composition)
        end

        @follow_up.update!(metadata: metadata)
      end

      # The AI returns chosen_template.index; we resolve the actual candidate from
      # our own list (authoritative) and ignore any name/id/language drift.
      def apply_template_metadata(metadata, composition)
        candidate = resolved_candidate(composition)

        # Keep a generic body so AutoSendValidator's message_body check stays
        # satisfied; MessageSender ignores it for Api and uses it only as the
        # optional native body.
        metadata['message_body'] = composition['message_body'].to_s.strip.presence || Crm::FollowUps::AutoFollowupTouchBuilder::PLACEHOLDER_BODY
        # Persist the chosen template's Meta category so the 24h frequency cap can
        # target MARKETING only (Meta's 131049 cap is marketing-scoped). Api campaign
        # templates carry no category (nil) and are therefore never capped.
        metadata['template_category'] = candidate[:category].to_s.downcase.presence
        assign_template_channel_metadata(metadata, candidate, composition)
      end

      # Writes the channel-specific keys MessageSender needs (Api template id vs native
      # name/language/params), clearing the other channel's stale keys.
      def assign_template_channel_metadata(metadata, candidate, composition)
        if candidate[:kind].to_s == 'api'
          metadata['whatsapp_api_message_template_id'] = candidate[:id]
          metadata.delete('template_name')
          metadata.delete('template_language')
          # Channel::Api TemplateRenderer only substitutes contact name — positional
          # AI vars are unsupported there, so we never inject template_processed_params.
          metadata.delete('template_processed_params')
        else
          metadata['template_name'] = candidate[:name].to_s
          metadata['template_language'] = candidate[:language].presence || 'pt_BR'
          # O dado real do card (#1336) vence o que a IA escreveu na mesma posição.
          metadata['template_processed_params'] = stringify_template_variables(composition['template_variables']).merge(candidate[:filled].to_h)
          metadata.delete('whatsapp_api_message_template_id')
        end
      end

      # Resolve (and memoize) the candidate the AI picked by index. Returns nil when
      # the index is out of range / the AI declined (index -1) — that drives the
      # 'no_template' skip and the composable? gate.
      def resolved_candidate(composition)
        return @resolved_candidate if defined?(@resolved_candidate)

        index = composition.dig('chosen_template', 'index')
        @resolved_candidate =
          if index.is_a?(Integer) && index >= 0
            @candidates[index]
          end
      end

      # Marketing-cap: at most one MARKETING reengagement template per CONTACT per
      # 24h (Meta's 131049 cap is marketing-scoped, per-recipient). Only a marketing
      # template send is capped — free session messages AND utility templates are
      # uncapped. Scoped to the contact (not just this card): a contact can own
      # multiple cards across pipelines, so we check the most recent ai_followup
      # MARKETING template send across ALL of the contact's cards.
      def capped?
        return false unless marketing_template_send?

        last_contact_template_at.present? &&
          last_contact_template_at > (@now - MARKETING_CAP_WINDOW)
      end

      # This touch is being delivered as a MARKETING template (category persisted by
      # apply_template_metadata). Utility/api templates return false so they escape
      # the cap entirely.
      def marketing_template_send?
        @send_mode == :choose_template && base_metadata['template_category'].to_s == 'marketing'
      end

      # Newest sent_at across this contact's AI follow-ups (auto-followup OR callback)
      # that were delivered as a MARKETING template. Meta's 131049 cap is per-recipient
      # regardless of which AI path sent it, so both sources count (mirrors
      # CallbackRunner). Falls back to this card's state when the follow-up carries no
      # contact_id.
      def last_contact_template_at
        return @last_contact_template_at if defined?(@last_contact_template_at)

        contact_id = @follow_up.contact_id || @card.contact_id
        @last_contact_template_at =
          if contact_id.present?
            sent_ats = @card.account.crm_follow_ups
                            .where(contact_id: contact_id)
                            .where("metadata ->> 'source' IN (?)", Crm::FollowUps::MessageSender::AI_SOURCES)
                            .where("metadata ->> 'send_mode' = ?", 'template')
                            .where("metadata ->> 'template_category' = ?", 'marketing')
                            .pluck(Arel.sql("metadata ->> 'sent_at'"))
            sent_ats.filter_map { |value| parse_time(value) }.max
          else
            parse_time(state['last_marketing_template_sent_at'].presence)
          end
      end

      def reschedule_for_cap
        timezone = resolved_timezone
        next_due = compute_due(@now + MARKETING_CAP_WINDOW, timezone)
        @follow_up.update!(due_at: next_due)
        merge_state!('next_due_at' => next_due.iso8601)
        log_activity('ai_followup_capped', next_due_at: next_due.iso8601, touch: touch)
        Result.rescheduled(@follow_up)
      end

      # ---- (e) delegate sending + (f) outcomes --------------------------------

      def handle_send_result(send_result)
        case send_result.status
        when :sent
          on_sent(send_result.message)
        when :skipped
          # Already delivered (idempotent guard inside MessageSender). Treat as sent
          # for cadence purposes without re-logging a new send.
          Result.skipped(@follow_up)
        when :opted_out
          stop_cadence('opt_out')
        else
          on_failed(send_result.error)
        end
      end

      def on_sent(message)
        now_iso = @now.iso8601
        updates = { 'last_sent_at' => now_iso }
        # Only MARKETING template sends feed the 24h frequency-cap fallback marker
        # (contact-scoped query is authoritative; this covers follow-ups with no
        # contact_id). Utility/free_form sends are uncapped.
        updates['last_marketing_template_sent_at'] = now_iso if marketing_template_send?
        # Marca só depois de a mensagem sair de fato: um aviso que falhou no envio não gasta a cota.
        updates['status_notice_sent'] = true if base_metadata['message_kind'].to_s == 'aviso_andamento'
        merge_state!(updates)
        record_touch!('sent')
        # A successful send clears any prior consecutive-failure streak so a later
        # touch starts its own fresh retry budget.
        reset_retries!
        log_activity('ai_followup_sent', sent_activity_payload(message))

        schedule_next_touch
        Result.sent(@follow_up)
      end

      # O toque pelo WhatsApp API fica explicado na timeline: o transporte e por que o template não serviu.
      def sent_activity_payload(message)
        payload = { touch: touch, send_mode: send_mode_label, message_id: message&.id }
        return payload unless hybrid_free_form?

        payload.merge(delivery_transport: Crm::FollowUps::MessageSender::WHATSAPP_API_TRANSPORT, hybrid_free_form_reason: @hybrid_reason)
      end

      def on_failed(error)
        fail_touch(error)
      end

      # Bounded-retry handler shared by compose failures and send failures. Bumps a
      # consecutive-failure counter on the follow_up. Below MAX_RETRIES we keep the
      # SAME touch alive: DueProcessor stays pending and bumps due_at by the backoff
      # so the next sweep re-runs it (mirrors the :rescheduled cap deferral). At the
      # budget we finalize the cadence here (state inactive + siblings canceled) and
      # tell DueProcessor to mark the follow_up done so the planner can re-evaluate.
      def fail_touch(error)
        attempts = increment_retries!
        # Citação não conferida esgota o mesmo orçamento de tentativas de uma falha de rede, mas não
        # pode ser registrada como se fosse: quem investigar depois precisa distinguir "a IA não
        # provou o que afirmou" de "o WhatsApp caiu".
        reason = error.to_s == 'unverified_quote' ? 'unverified_quote' : 'send_failed'

        if attempts >= MAX_RETRIES
          cancel_pending_siblings
          merge_state!('active' => false, 'spent' => true, 'stopped_reason' => reason, 'next_due_at' => nil)
          record_touch!('skipped', reason)
          log_activity('ai_followup_failed', touch: touch, error: error.to_s, attempts: attempts, final: true)
          Result.failed_final(@follow_up, error)
        else
          retry_at = compute_due(@now + RETRY_BACKOFF)
          log_activity('ai_followup_failed', touch: touch, error: error.to_s, attempts: attempts, retry_at: retry_at.iso8601)
          Result.failed(@follow_up, error, retry_at)
        end
      end

      def schedule_next_touch
        if touch < max_touches
          next_touch = touch + 1
          timezone = resolved_timezone
          target = cadence_anchor_at + interval_hours(next_touch).hours
          # Keep the configured gap when multiple overdue touches would otherwise land together.
          gap = [interval_hours(next_touch) - interval_hours(touch), 1].max.hours
          target = @now + gap if target <= @now
          due_at = compute_due(target, timezone)
          Crm::FollowUps::AutoFollowupTouchBuilder.new(card: @card, touch: next_touch, due_at: due_at, timezone: timezone).perform
          merge_state!('active' => true, 'touch' => next_touch, 'next_due_at' => due_at.iso8601)
        else
          # (3) cadence reached its budget — mark the card spent so the planner
          # never auto-replans it (only a manual reset re-arms a new cycle).
          merge_state!('active' => false, 'spent' => true, 'stopped_reason' => 'max_touches', 'next_due_at' => nil)
          log_activity('ai_followup_completed', touch: touch)
        end
      end

      # ---- stop / skip helpers -------------------------------------------------

      # Hard auto-stop (won/lost/archived, opt-out, reply, spent). Terminal => spent, exceto a
      # exclusão por contato: não gasta o ciclo, para o planner voltar a armar quando reativarem. O grupo também não gasta:
      # o planner não arma de novo em modo mensagem, e o funil pode passar para o modo lembrete (#3337).
      def stop_cadence(reason)
        cancel_pending_siblings
        spent = [CONTACT_DISABLED_REASON, Crm::FollowUps::MessageSender::GROUP_REASON].exclude?(reason)
        merge_state!('active' => false, 'spent' => spent, 'stopped_reason' => reason, 'next_due_at' => nil)
        log_activity('ai_followup_stopped', reason: reason, touch: touch)
        Result.stopped(@follow_up)
      end

      # Closure/satisfaction detected by the brain: stop the whole cadence with a
      # distinct reason so the drawer shows "Não enviado: conversa encerrada".
      def stop_closure
        cancel_pending_siblings
        merge_state!('active' => false, 'spent' => true, 'stopped_reason' => 'conversation_closed', 'next_due_at' => nil)
        record_touch!('skipped', 'conversation_closed')
        log_activity('ai_followup_stopped', reason: 'conversation_closed', touch: touch)
        Result.skipped(@follow_up)
      end

      # Skip-safe no-send (no open loop / low confidence / no suitable template).
      # Terminal => mark spent so the planner does not immediately re-arm.
      def skip(reason)
        cancel_pending_siblings
        merge_state!('active' => false, 'spent' => true, 'stopped_reason' => reason, 'next_due_at' => nil)
        record_touch!('skipped', reason)
        log_activity('ai_followup_stopped', reason: reason, touch: touch)
        Result.skipped(@follow_up)
      end

      # Cancel every other still-pending ai_followup touch on this card so a hard
      # stop kills the whole cadence, not just the current touch.
      def cancel_pending_siblings
        @card.follow_ups.active.where.not(id: @follow_up.id).find_each do |sibling|
          next unless sibling.metadata.to_h['source'] == 'ai_followup'

          sibling.update!(status: :canceled)
        end
      end

      # ---- metadata / state plumbing ------------------------------------------

      def base_metadata
        (@follow_up.metadata || {}).to_h.stringify_keys
      end

      # Consecutive-failure counter for THIS touch, stored on the follow_up metadata
      # so it survives across due-sweep retries of the same row.
      def increment_retries!
        metadata = base_metadata
        attempts = metadata['retries'].to_i + 1
        metadata['retries'] = attempts
        @follow_up.update!(metadata: metadata)
        attempts
      end

      def reset_retries!
        return if base_metadata['retries'].blank?

        metadata = base_metadata
        metadata.delete('retries')
        @follow_up.update!(metadata: metadata)
      end

      def state
        (@card.metadata || {}).fetch('ai', {}).to_h.fetch('auto_followup_state', {}).to_h
      end

      # Merge into card.metadata.ai.auto_followup_state without clobbering sibling
      # ai_* metadata (last_evaluated_at, value_source, etc.). Always (re)stamps
      # 'max_touches' so the drawer's 'N de M usados' denominator is correct even
      # for cadences seeded before max_touches was persisted by the planner.
      def merge_state!(changes)
        metadata = (@card.metadata || {}).deep_dup
        metadata['ai'] ||= {}
        metadata['ai']['auto_followup_state'] = state.merge('max_touches' => max_touches).merge(changes)
        @card.update!(metadata: metadata)
      end

      # (e) Append a per-touch record for the drawer timeline. Outcome is one of
      # 'sent'|'skipped'|'stopped'. For a free_form send mode is 'free_form'; for a
      # template send it carries the chosen template name; skips carry the reason.
      def record_touch!(outcome, reason = nil)
        entry = { 'touch' => touch, 'at' => @now.iso8601, 'outcome' => outcome }
        if outcome == 'sent'
          entry['mode'] = @send_mode == :choose_template ? 'template' : 'free_form'
          entry['template_name'] = base_metadata['template_name'].presence if @send_mode == :choose_template
          append_hybrid_transport(entry) if hybrid_free_form?
        end
        entry['reason'] = reason if reason.present?

        touches = Array(state['touches']).map(&:to_h)
        touches << entry
        merge_state!('touches' => touches)
      end

      def append_hybrid_transport(entry)
        entry['transport'] = Crm::FollowUps::MessageSender::WHATSAPP_API_TRANSPORT
        entry['hybrid_reason'] = @hybrid_reason
      end

      # ---- config / channel helpers -------------------------------------------

      def config
        @config ||= Crm::Ai::Config.auto_followup_settings(@card.pipeline)
      end

      def touch
        @follow_up.metadata.to_h['touch'].to_i
      end

      def max_touches
        config['max_touches'].to_i
      end

      def interval_hours(touch_number)
        intervals = Array(config['intervals_hours'])
        # touch N is sent at intervals_hours[N-1]; default to the last interval.
        intervals[touch_number - 1].presence&.to_i || intervals.last.to_i
      end

      def messaging_window
        @messaging_window ||= Crm::FollowUps::MessagingWindow.new(@follow_up.conversation, at: @now)
      end

      def stringify_template_variables(variables)
        variables.to_h.transform_values(&:to_s)
      end

      def credential_resolver
        @credential_resolver ||= Crm::Ai::CredentialResolver.new(account: @card.account)
      end

      # ---- quiet-hours-aware due scheduling -----------------------------------

      # Clamp a candidate due time into the configured quiet-hours window
      # [start, end) in the contact's timezone (fallback account tz). If the
      # candidate falls before start, push to start the same day; if at/after end,
      # push to start the next day. No jitter in MVP.
      def compute_due(candidate, timezone = resolved_timezone)
        Crm::FollowUps::AllowedSchedule.new(config: config, timezone: timezone).next_at(candidate)
      end

      # MUST match AutoFollowupPlanner#resolved_timezone. Never blank (falls back
      # to the configurable default so the next touch always anchors to a real
      # local wall time).
      def resolved_timezone
        Crm::Timezone::Resolver.new(
          contact: @follow_up.contact || @card.contact, account: @card.account
        ).name_or_default
      end

      # Ver Crm::FollowUps::CadenceAnchor: o relógio da cadência conta da última mensagem REAL da
      # conversa (cliente, humano ou bot), nunca dos toques da própria IA.
      def cadence_anchor_at
        Crm::FollowUps::CadenceAnchor.new(@follow_up.conversation).at || @follow_up.created_at
      end

      def parse_time(value)
        Time.zone.parse(value.to_s)
      rescue ArgumentError, TypeError
        nil
      end

      def log_activity(event_type, payload = {})
        Crm::ActivityLogger.new(
          card: @card,
          actor: nil,
          event_type: event_type,
          conversation: @follow_up.conversation,
          payload: payload.merge(follow_up_id: @follow_up.id)
        ).perform
      end
    end
  end
end
