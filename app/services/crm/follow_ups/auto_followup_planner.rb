module Crm
  module FollowUps
    # Scans ONE pipeline (auto_followup enabled) for cards whose primary
    # WhatsApp conversation has STALLED, and creates touch #1 of the AI
    # follow-up cadence for each newly-stalled, eligible card.
    #
    # Eligibility (all must hold):
    #   * card.open?                              (not won/lost/archived)
    #   * primary conversation present + WhatsApp-capable (MessagingWindow)
    #   * NO active ai_followup cadence already   (state.active != true AND no
    #     active Crm::FollowUp with metadata.source == 'ai_followup')
    #   * TWO-WAY conversation: >= 2 inbound (contact) messages AND >= 2 outbound
    #     (agent/AI, non-private) messages — don't chase a barely-started thread
    #   * last real message (CadenceAnchor) >= the FIRST configured send interval ago
    #
    # The "radar" (eligibility threshold) is DERIVED from the user's first send
    # interval (intervals_hours[0]) — never a fixed value — so a short cadence
    # (e.g. 1h/2h/3h) is picked up in time instead of waiting on a hardcoded
    # idle gate. Touch #1 due_at = CadenceAnchor + intervals_hours[0], clamped
    # into quiet hours (already inside the 24h window when that interval < 24h).
    class AutoFollowupPlanner
      # Conversa precisa ter tido troca REAL dos dois lados antes de iniciar o follow-up.
      MIN_CONTACT_MESSAGES = 2
      MIN_AGENT_MESSAGES = 2
      # Retorno combinado com o cliente: enquanto pendente com data futura, segura a cadência. O lembrete de Atender
      # segura pela regra de uma mensagem por vez por card (Crm::FollowUps::UmaMensagemPorVez, #1589).
      DATED_SOURCES = %w[ai_callback].freeze

      def initialize(pipeline:, now: Time.current)
        @pipeline = pipeline
        @now = now
        @config = Crm::Ai::Config.auto_followup_settings(pipeline)
      end

      def perform
        return 0 unless @config[:enabled]

        planned = 0
        # Radar = the first send interval, so touch #1 is never scheduled in the
        # past relative to a separate, larger idle gate (the old bug). A card is
        # eligible exactly once it has been idle for the time the user picked for
        # the first follow-up.
        cutoff = first_interval_hours.hours.before(@now)

        @pipeline.cards.open.find_each do |card|
          planned += 1 if plan_for(card, cutoff)
        end
        planned
      end

      private

      def plan_for(card, cutoff)
        conversation = card.primary_conversation
        return false if conversation.blank?
        # SEM trava pelo agente de IA (decisão do PO): quem decide enviar o follow é o próprio cérebro
        # do follow-up (Crm::Ai::FollowUpComposer#should_send, que lê a conversa antes de enviar). Um
        # agente de IA no comando NÃO bloqueia mais a cadência — a guarda `native_agent_active?` foi
        # removida (contas só-IA, como a 6, PRECISAM de follow-up).
        return false unless Crm::FollowUps::MessagingWindow.new(conversation, at: @now).whatsapp_capable?
        return false if cadence_active?(card) || cadence_spent?(card) || opted_out?(card) || opt_out_undecided?(card)
        return false if pending_callback?(card) || Crm::FollowUps::UmaMensagemPorVez.new(card, now: @now).automatico_espera?
        return false if Crm::Ai::Config.contact_followup_disabled?(conversation.contact, conversation: conversation) || grupo_calado?(conversation)
        return false unless sufficient_two_way_exchange?(conversation)

        anchor_at = Crm::FollowUps::CadenceAnchor.new(conversation).at
        return false if anchor_at.blank?
        return false if anchor_at > cutoff

        create_first_touch(card, anchor_at).present?
      end

      # Em grupo do WhatsApp a IA não escreve (#3337): a cadência não começa. No modo lembrete nada vai ao grupo, só à equipe.
      def grupo_calado?(conversation)
        @config[:mode] != 'ai_reminder' && Crm::WhatsappGroupDetector.group_conversation?(conversation)
      end

      # Só inicia se a conversa principal teve mão dupla real: >= 2 mensagens do cliente E >= 2 do
      # agente. "Agente" = mensagens outgoing (humano OU IA/bot); ignora notas privadas, eventos de
      # sistema (activity) e templates automáticos — só conta troca real com o cliente. Usa os scopes
      # do enum (WHERE message_type = 0/1), sem depender de como group(:message_type) chaveia.
      # #3637: cada ligação atendida é uma troca dos dois lados (uma do cliente e uma nossa). O cartão da ligação da API
      # oficial (#3759) não conta de novo como mensagem do cliente. Nem a propaganda por lista de transmissão (#4265).
      def sufficient_two_way_exchange?(conversation)
        non_private = Crm::Ai::Ligacoes.sem_cartoes(conversation.messages.sem_importadas.where(private: false))
        ligacoes = Crm::Ai::Ligacoes.atendidas(conversation.account_id, conversation.id)
        ::Waha::ListaDeTransmissao.sem_as_da_equipe(non_private.incoming).count + ligacoes >= MIN_CONTACT_MESSAGES &&
          non_private.outgoing.count + ligacoes >= MIN_AGENT_MESSAGES
      end

      # GUARDA: NÃO inicia a cadência genérica de auto-followup se o card tem um RETORNO POR DATA
      # (ai_callback) pendente com data futura — o cliente já disse QUANDO voltar; não perturbar antes.
      # Depois que o callback dispara (vira done/overdue), o card volta a ser elegível normalmente.
      def pending_callback?(card)
        card.follow_ups.active.any? do |follow_up|
          DATED_SOURCES.include?(follow_up.metadata.to_h['source']) &&
            follow_up.due_at.present? && follow_up.due_at > @now
        end
      end

      def cadence_active?(card)
        state = card.metadata.to_h.dig('ai', 'auto_followup_state') || {}
        return true if state['active'] == true

        card.follow_ups.active.any? do |follow_up|
          follow_up.metadata.to_h['source'] == 'ai_followup'
        end
      end

      # BUDGET PER CARD, ONCE: a card whose cadence has run to a terminal state
      # is marked spent by the runner. The planner must NEVER auto-re-arm a spent
      # card, even if the contact later replies and goes silent again. Only a
      # manual RESET (which clears spent) re-arms a new cycle.
      def cadence_spent?(card)
        card.metadata.to_h.dig('ai', 'auto_followup_state', 'spent') == true
      end

      # Pedido de opt-out é revogação permanente, não pausa de um ciclo: sem esta guarda o cliente
      # respondia SAIR, a cadência morria, e a varredura seguinte re-armava tudo do zero — inclusive
      # zerando a própria marca de opt-out em #write_state. Quem quiser voltar a acionar o card usa o
      # RESET manual do drawer (cards_controller#reset_auto_followup), que limpa a marca de propósito.
      # BOOLEAN.cast e não `== true`: o valor vem de jsonb e o runner (auto_followup_runner) já lê o
      # mesmo campo de forma permissiva. Com igualdade estrita, um "true" string vindo de backfill ou
      # de round-trip externo faria a guarda de LGPD falhar ABERTA — silenciosamente re-armando quem
      # pediu para sair. Numa guarda de consentimento, a falha tem que ser para o lado fechado.
      def opted_out?(card)
        Crm::Ai::Config::BOOLEAN.cast(card.metadata.to_h.dig('ai', 'auto_followup_state', 'opted_out'))
      end

      # A resposta que parou a cadência ainda não foi decidida pelo modelo (pendente) ou a decisão falhou (#1317). Pode ter
      # sido um SAIR: re-armar agora seria falhar ABERTO. Só libera com decisão "não é pedido de parar" ou com o RESET
      # manual, que apaga o estado. Card sem a chave (anterior à decisão pelo modelo) segue a regra antiga.
      def opt_out_undecided?(card)
        decision = card.metadata.to_h.dig('ai', 'auto_followup_state', 'opt_out_decision')
        decision.present? && Crm::FollowUps::OptOutDecision::CLEARED.exclude?(decision)
      end

      # Com o card travado e relido (#2100): a varredura leu o card sem trava, e um arquivamento (Crm::Cards::Archiver)
      # que terminasse no meio deixava a 1ª vez criada e o estado `active: true` gravado num card arquivado. Relido, o
      # card que não está mais aberto, que mudou de funil, cujo funil foi arquivado ("Guardar junto", que segura o card até confirmar), que
      # outra varredura já armou ou cujo cliente pediu para sair fica como está (o write_state regrava o estado inteiro:
      # com o card lido antes, apagava um opted_out gravado no meio). Criar a vez com o card travado é o que o
      # arquivamento espera (2ª passagem dele). Nenhum lembrete é travado antes: sem ciclo com o DueProcessor.
      # FOR NO KEY UPDATE: só colunas comuns mudam, e o INSERT com chave para o card (atividade, lembrete) não espera.
      def create_first_touch(card, anchor_at)
        Crm::Card.transaction do
          card.lock!('FOR NO KEY UPDATE')
          next unless card.open? && card.pipeline_id == @pipeline.id && card.pipeline.active?
          next if cadence_active?(card) || cadence_spent?(card) || opted_out?(card) || opt_out_undecided?(card)

          arm_first_touch(card, anchor_at)
        end
      end

      def arm_first_touch(card, anchor_at)
        timezone = resolved_timezone(card)
        due_at = compute_first_due(anchor_at, timezone)

        follow_up = Crm::FollowUps::AutoFollowupTouchBuilder.new(
          card: card,
          touch: 1,
          due_at: due_at,
          timezone: timezone
        ).perform

        write_state(card, due_at)
        Crm::FollowUps::CardNextDueUpdater.update(card)
        log_planned(card, follow_up, anchor_at)
        follow_up
      end

      # Touch #1 fires intervals_hours[0] after the cadence anchor — the SAME value
      # that gates eligibility — so once a card is picked up the send time is
      # "now or just past" and fires on the next quiet-hours slot, never late.
      def compute_first_due(anchor_at, timezone)
        target = anchor_at + first_interval_hours.hours
        target = @now if target < @now
        clamp_into_quiet_hours(target, timezone)
      end

      def clamp_into_quiet_hours(time, timezone)
        Crm::FollowUps::AllowedSchedule.new(config: @config, timezone: timezone).next_at(time)
      end

      # Resolves the cadence timezone (contact -> contact country -> account
      # reporting_timezone -> configurable default). MUST match
      # AutoFollowupRunner#resolved_timezone so touch #1 (planner) and touch #2+
      # (runner) clamp to the SAME local window. Never blank.
      def resolved_timezone(card)
        Crm::Timezone::Resolver.new(contact: card.contact, account: @pipeline.account).name_or_default
      end

      # Seed the full cadence-state shape the runner and the card drawer rely on:
      # 'spent' (budget-per-card gate), 'touches' (drawer mini-timeline) and
      # 'max_touches' (the 'N de M usados' denominator). No template is pre-seeded —
      # the AI chooses it at send time (see AutoFollowupTouchBuilder).
      def write_state(card, due_at)
        metadata = card.metadata.to_h.deep_dup
        metadata['ai'] ||= {}
        metadata['ai']['auto_followup_state'] = {
          'active' => true,
          'spent' => false,
          'touch' => 1,
          'max_touches' => @config[:max_touches].to_i,
          'touches' => [],
          'next_due_at' => due_at.utc.iso8601,
          'last_sent_at' => nil,
          'stopped_reason' => nil,
          'opted_out' => false,
          'last_marketing_template_sent_at' => nil
        }
        card.update!(metadata: metadata)
      end

      def log_planned(card, follow_up, anchor_at)
        Crm::ActivityLogger.new(
          card: card,
          actor: nil,
          event_type: 'ai_followup_planned',
          conversation: card.primary_conversation,
          payload: {
            follow_up_id: follow_up.id,
            touch: 1,
            due_at: follow_up.due_at&.utc&.iso8601,
            last_message_role: last_message_role(card.primary_conversation),
            anchor_at: anchor_at.utc.iso8601
          }
        ).perform
      end

      # 'customer' when the conversation's most recent non-activity message is
      # inbound (they asked, we went silent); 'agent' when it is outgoing/template
      # (we asked, they went silent). Drives the composer stall-type prompt.
      # #3637: a ligação encerrada também conta; a que o cliente fez sem ninguém atender é 'customer', as outras 'agent'.
      # #4265: a propaganda por lista de transmissão não é o cliente esperando resposta.
      def last_message_role(conversation)
        mensagens = Crm::Ai::Ligacoes.com_linhas(conversation.messages.sem_importadas, conversation.account_id, conversation.id,
                                                 tipos: %i[incoming outgoing template])
        last = ::Waha::ListaDeTransmissao.sem_as_da_equipe(mensagens).reorder(id: :desc).first
        return 'customer' if last.nil?
        return last.incoming? ? 'customer' : 'agent' unless Crm::Ai::Ligacoes.cartao?(last)

        call = last.call
        call.incoming? && !Crm::Ai::Ligacoes.atendida?(call) ? 'customer' : 'agent'
      end

      # The first send interval drives BOTH the radar (eligibility) and touch #1's
      # due time. trigger_idle_hours is no longer read here (kept in config only
      # for backward-compatible payloads); the user controls a single time.
      def first_interval_hours
        intervals = Array(@config[:intervals_hours])
        intervals[0].to_i.positive? ? intervals[0].to_i : 20
      end
    end
  end
end
