module Autonomia
  module Agents
    module Operate
      # Fase C "Operar" — ouve `message.created` e dispara a resposta do agente
      # nativo. ESPELHA o mecanismo do CRM (`Crm::ConversationObserverListener`):
      # herda de BaseListener (Singleton), registra-se no array `listeners` do
      # AsyncDispatcher (Sidekiq), e SÓ enfileira um job — toda decisão cara
      # (DB/estado/IA) vive no ReplyJob.
      #
      # ANTI-LOOP / ZERO REGRESSÃO: este listener só age para mensagens INCOMING,
      # públicas (não private) e não-activity, com a feature flag ligada. A
      # resposta OUTGOING do próprio bot (sender AgentBot) NUNCA é incoming, logo
      # nunca re-dispara o processamento. Em qualquer outro caso: no-op silencioso
      # e barato (sem tocar o core de mensagens).
      class MessageListener < BaseListener
        def message_created(event)
          message = event.data[:message]
          return if ignored?(message)

          # Gate POR CONTA: ENV master + feature `autonomia_agents` da conta DESTA
          # mensagem (rodamos fora de request, sem Current.account). message.account
          # é o caminho canônico do core; a conta certa é a dona da conversa/inbox.
          return unless ::Autonomia::Agents::Config.enabled?(message.account)
          return if recovery_pending?(message)
          # #3306: quem responde esta mensagem é o caminho de "só para quem segue" dos comentários.
          return if ::Crm::MetaAds::ComentariosIa::Toque.assumiu?(message)
          # #4145: o pedido de link novo de "Meus seguros" já tem resposta.
          return if ::Carteira::MeusSeguros::LinkNovo.atendida?(message)

          # vínculo (AgentInbox) + agent.enabled?/active? + conversa pending +
          # unassigned são checados no Job (precisam de DB). Aqui só o mínimo barato.
          ::Autonomia::Agents::Operate::ReplyJob.perform_later(message.conversation_id, message.id)
        end

        private

        def ignored?(message)
          message.blank? ||
            !message.incoming? ||      # ANTI-LOOP: só mensagens do contato disparam
            message.private? ||        # nunca processa notas privadas
            message.activity? ||       # eventos de atividade não são respondíveis
            message.voice_call? ||     # o cartão da ligação (#3759): quem atende é a voz, e o turno de depois escreve
            message.conversation_id.blank? ||
            ::MensagemComAEquipe.marcada?(message) # #3794 (D14) e #4265: e-mail com mais de 24 h e lista de transmissão
        end

        # Aviso de "mensagem não suportada" do WhatsApp com recuperação em curso (chat#1489): a conta tem a flag
        # `whatsapp_hybrid_recovery` e a mensagem está `hybrid_recovery: pending`. A IA espera; quem decide chamá-la,
        # uma vez, é a recuperação (WhatsappHybrid::RecoveryAiWake / Operate::NaoSuportada). Sem a flag, ou sem
        # recuperação (caixa sem WhatsApp API pronto, tipo que não é mensagem nova), igual à main.
        def recovery_pending?(message)
          message.inbox&.channel_type == 'Channel::Whatsapp' &&
            message.account.feature_enabled?(::WhatsappHybrid::UnsupportedRecovery::FEATURE) &&
            ::WhatsappHybrid::UnsupportedRecovery.pending?(message)
        end
      end
    end
  end
end
