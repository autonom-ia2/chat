class Conversations::EventDataPresenter < SimpleDelegator
  def push_data
    api_reply = whatsapp_api_reply? # fork: calculado uma vez para as chaves do WhatsApp API
    {
      additional_attributes: additional_attributes,
      **push_reply_state,
      **whatsapp_api_fields(api_reply), # fork chat#1067 e chat#1709: aviso no editor, tipos ricos nativos, reagir/editar
      channel: inbox.try(:channel_type),
      contact_inbox: contact_inbox,
      id: display_id,
      inbox_id: inbox_id,
      messages: push_messages,
      labels: label_list,
      meta: push_meta,
      status: status,
      custom_attributes: custom_attributes,
      snoozed_until: snoozed_until,
      unread_count: message_summary.unread_count,
      first_reply_created_at: first_reply_created_at,
      priority: priority,
      waiting_since: waiting_since.to_i,
      handoff_invite: crm_handoff_invite,
      **push_timestamps
    }
  end

  # Like #push_data but with message text normalized for external integrations (webhooks).
  def webhook_data
    push_data.merge(
      account: account.webhook_data,
      messages: webhook_push_messages
    )
  end

  # The widget learns the conversation's id, inbox, read state and status, not the contact or the agents
  def widget_data
    {
      id: display_id,
      inbox_id: inbox_id,
      contact_last_seen_at: contact_last_seen_at.to_i,
      status: status
    }
  end

  private

  # fork chat#1067 e chat#1709: as chaves do WhatsApp API, com o `whatsapp_api_reply?` calculado uma vez.
  def whatsapp_api_fields(api_reply)
    {
      whatsapp_api_reply: api_reply,
      whatsapp_api_rich_native: Waha::RichNative.types_for(__getobj__, api_reply: api_reply),
      whatsapp_api_message_actions: Waha::RichNative::WahaInbox.message_actions_for(__getobj__),
      whatsapp_api_group: Waha::RichNative.api_group?(__getobj__)
    }
  end

  # Convite R3 pendente do card CRM vinculado (badge na lista de conversas).
  # Só consulta quando o CRM AI está ligado; olha todos os cards abertos da
  # conversa, o assunto atual primeiro (#1197) — sem card aberto, o assunto atual
  # (#1141); nil quando não há convite ativo — o front não renderiza.
  def crm_handoff_invite
    # Referência direta (sem defined?): defined? não dispara o autoload do
    # Zeitwerk e retornava nil com Crm::Ai ainda não carregado no processo.
    return unless Crm::Ai::Config.enabled?

    cards = Crm::Cards::ConversationCardFinder.new(account: account).all(self).to_a
    candidates = cards.select(&:open?).presence || cards.first(1)
    candidates.lazy.filter_map { |card| Crm::Ai::HandoffInvitePayload.for_card(card) }.first
  end

  def push_messages
    [messages.where(account_id: account_id).chat.last&.push_event_data].compact
  end

  def webhook_push_messages
    [messages.where(account_id: account_id).chat.last&.webhook_push_event_data].compact
  end

  def push_reply_state
    {
      anonymous_caller: contact_inbox&.anonymous_caller?,
      can_reply: can_reply?
    }
  end

  def push_meta
    {
      sender: contact.push_event_data,
      assignee: assigned_entity&.push_event_data,
      assignee_type: assignee_type,
      team: team&.push_event_data,
      hmac_verified: contact_inbox&.hmac_verified
    }
  end

  def push_timestamps
    {
      agent_last_seen_at: agent_last_seen_at.to_i,
      contact_last_seen_at: contact_last_seen_at.to_i,
      last_activity_at: last_activity_at.to_i,
      last_message_at: last_message_at&.to_f,
      timestamp: last_activity_at.to_i,
      created_at: created_at.to_i,
      updated_at: updated_at.to_f
    }
  end
end
Conversations::EventDataPresenter.prepend_mod_with('Conversations::EventDataPresenter')
