class Crm::ConversationObserverListener < BaseListener
  def message_created(event)
    return unless Crm::Config.enabled?

    message = event.data[:message]
    return if ignored_message?(message)

    Crm::SyncConversationCardJob.perform_later(message.conversation_id, message.id)
    # Multifunil (#1145): só mensagem do cliente, e só em caixa com a IA de assunto ligada.
    Crm::Subjects.identificar_depois(message)
    # IA entende a conversa F4 (flag `crm_ia_leitor_de_midia`): o anexo é lido na chegada, uma vez, para todas as IAs.
    Crm::Ai::LeitorDeMidia.ler_depois(message)
  end

  # SLA auto-apply v1 (gatilho "conversa criada"): hand off to a job so listener
  # stays fast; all gating (feature flag, policy match, groups) lives in the job.
  def conversation_created(event)
    return unless Crm::Config.enabled?

    conversation, = extract_conversation_and_account(event)
    return if conversation&.id.blank?

    Crm::SlaAutoApplyJob.perform_later(conversation.id)
  end

  # Keep the card's real-time "responsible" in sync when the conversation is
  # (un)assigned: re-sync the card (mirrors owner, re-broadcasts to the board).
  def assignee_changed(event)
    return unless Crm::Config.enabled?

    conversation, = extract_conversation_and_account(event)
    return if conversation&.id.blank?

    # A devolução à IA é carimbada ANTES da avaliação que esta mesma mudança enfileira (chat#632): sem o carimbo, a
    # avaliação relia a fala antiga do agente e passava a conversa à equipe de novo.
    registrar_devolucao(conversation, event)
    Crm::SyncConversationCardJob.perform_later(conversation.id)
    enqueue_handoff_pickup(conversation, event)
    # Decisão "a" (#1606): o aviso "O assunto virou X" era da pessoa de antes.
    Crm::Repasse.limpar_se_mudou_de_mao!(conversation)
  end

  # Keep the card's team in sync on a team-only reassignment (e.g. an Autonomia
  # native-agent handoff with strategy 'assign_team', which updates team without
  # touching the assignee). Without this, a team change never enqueues a card
  # sync and the card's team_id lags. Mirrors assignee_changed; same idempotent
  # job; purely additive (assignee/message paths unchanged).
  def team_changed(event)
    return unless Crm::Config.enabled?

    conversation, = extract_conversation_and_account(event)
    return if conversation&.id.blank?

    Crm::SyncConversationCardJob.perform_later(conversation.id)
  end

  # Labels live on the conversation, not the card, so a label change never triggers
  # a card upsert: re-broadcast the linked cards instead so the board pill/filters
  # stay consistent in realtime. changed_attributes carries previous_changes, whose
  # keys are strings ('label_list' is in Conversation#list_of_keys).
  def conversation_updated(event)
    return unless Crm::Config.enabled?

    conversation, = extract_conversation_and_account(event)
    return if conversation&.id.blank?
    return unless event.data[:changed_attributes]&.key?('label_list')

    Crm::Cards::RebroadcastConversationCardsJob.perform_later(conversation.id)
  end

  # Decisão "a" (#1606): conversa resolvida ou adiada sai do aviso "O assunto virou X"; na reabertura ele não volta.
  def conversation_status_changed(event)
    return unless Crm::Config.enabled?

    conversation, = extract_conversation_and_account(event)
    return unless conversation&.resolved? || conversation&.snoozed?

    Crm::Repasse.limpar!(conversation)
  end

  # #3637: a ligação perdida e o resumo pronto reavaliam o card (Crm::ReavaliarPelaLigacaoJob). A recebida não: no toque
  # ainda não há o que ler.
  def ligacao_perdida(event) = reavaliar_pela_ligacao(event)
  def ligacao_encerrada_com_resumo(event) = reavaliar_pela_ligacao(event)

  private

  def reavaliar_pela_ligacao(event)
    return unless Crm::Config.enabled?

    call = event.data[:call]
    Crm::ReavaliarPelaLigacaoJob.perform_later(call.conversation_id) if call&.conversation_id
  end

  # Falha ao carimbar não pode custar a sincronização do card nem o registro de quem pegou o convite, que vêm logo
  # depois: fica no log.
  def registrar_devolucao(conversation, event)
    return unless Crm::Ai::Config.enabled?

    Crm::Ai::DevolucaoAIa.registrar!(conversation, event.timestamp)
  rescue StandardError => e
    Rails.logger.warn("[crm][handoff] devolução não carimbada conversa=#{conversation.id} #{e.class}")
  end

  # Telemetria de pega do convite R3 (só quando IA está ligada; o job é no-op
  # barato se não houver convite pendente). Passa snapshot do evento (assignee +
  # hora) para não medir o atraso da fila nem creditar reatribuição posterior.
  def enqueue_handoff_pickup(conversation, event)
    return unless Crm::Ai::Config.enabled?

    Crm::Ai::HandoffPickupJob.perform_later(conversation.id, conversation.assignee_id, event.timestamp.iso8601)
  end

  # #2395: a conversa do conector do WhatsApp (avisos de QR e de vínculo, Waha::IntegracaoDoConector) não é de cliente.
  def ignored_message?(message)
    message.blank? ||
      message.conversation_id.blank? ||
      message.activity? ||
      message.private? ||
      Waha::IntegracaoDoConector.da_integracao?(message.conversation)
  end
end
