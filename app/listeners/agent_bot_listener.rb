class AgentBotListener < BaseListener
  def conversation_resolved(event)
    conversation = extract_conversation_and_account(event)[0]
    inbox = conversation.inbox
    event_name = __method__.to_s
    payload = conversation.webhook_data.merge(event: event_name)
    agent_bots_for(inbox, conversation).each { |agent_bot| process_webhook_bot_event(agent_bot, payload) }
  end

  def conversation_opened(event)
    conversation = extract_conversation_and_account(event)[0]
    inbox = conversation.inbox
    event_name = __method__.to_s
    payload = conversation.webhook_data.merge(event: event_name)
    agent_bots_for(inbox, conversation).each { |agent_bot| process_webhook_bot_event(agent_bot, payload) }
  end

  def conversation_status_changed(event)
    conversation = extract_conversation_and_account(event)[0]
    changed_attributes = extract_changed_attributes(event)
    inbox = conversation.inbox
    event_name = __method__.to_s
    payload = conversation.webhook_data.merge(event: event_name, changed_attributes: changed_attributes)
    agent_bots_for(inbox, conversation).each { |agent_bot| process_webhook_bot_event(agent_bot, payload) }
  end

  def conversation_updated(event)
    conversation = extract_conversation_and_account(event)[0]
    changed_attributes = extract_changed_attributes(event)
    inbox = conversation.inbox
    event_name = __method__.to_s
    payload = conversation.webhook_data.merge(event: event_name, changed_attributes: changed_attributes)
    agent_bots_for(inbox, conversation).each { |agent_bot| process_webhook_bot_event(agent_bot, payload) }
  end

  def message_created(event)
    message = extract_message_and_account(event)[0]
    return unless message.webhook_sendable?
    # Fork (#3306): the comment path answers this message itself.
    return if Crm::MetaAds::ComentariosIa::Toque.assumiu?(message)
    # Fork (#4145): the request for a new link is answered on its own.
    return if Carteira::MeusSeguros::LinkNovo.atendida?(message)
    return if whatsapp_api_campaign_message?(message)
    # #3794 (D14) e #4265: e-mail com mais de 24 h e mensagem de lista de transmissão ficam com a equipe.
    return if MensagemComAEquipe.marcada?(message)

    # #4265: a que chegou atrasada espera um pouco, para a resposta que a equipe deu pelo celular chegar também.
    return Waha::MensagemAtrasadaJob.set(wait: Waha::MensagemAtrasada::ESPERA).perform_later(message) if Waha::MensagemAtrasada.atrasada?(message)

    avisar_robos(message)
  end

  def avisar_robos(message)
    return if Waha::MensagemAtrasada.respondida?(message)

    agent_bots_for(message.inbox, message.conversation).each { |agent_bot| process_message_event('message_created', agent_bot, message, nil) }
  end

  def message_updated(event)
    message = extract_message_and_account(event)[0]
    inbox = message.inbox
    return unless message.webhook_sendable?
    return if whatsapp_api_campaign_message?(message)

    method_name = __method__.to_s
    agent_bots_for(inbox, message.conversation).each { |agent_bot| process_message_event(method_name, agent_bot, message, event) }
  end

  def webwidget_triggered(event)
    contact_inbox = event.data[:contact_inbox]
    inbox = contact_inbox.inbox
    event_name = __method__.to_s
    payload = contact_inbox.webhook_data.merge(event: event_name)
    payload[:event_info] = event.data[:event_info]
    agent_bots_for(inbox).each { |agent_bot| process_webhook_bot_event(agent_bot, payload) }
  end

  private

  def agent_bots_for(inbox, conversation = nil)
    bots = [active_inbox_agent_bot(inbox)]
    bots << conversation.ai_assignee if conversation&.assignee_type == 'AgentBot'

    bots.compact.uniq
  end

  def active_inbox_agent_bot(inbox)
    return unless inbox.agent_bot_inbox&.active?

    inbox.agent_bot
  end

  def whatsapp_api_campaign_message?(message)
    message.additional_attributes&.key?('whatsapp_api_campaign_id')
  end

  def process_message_event(method_name, agent_bot, message, _event)
    # Only webhook bots are supported
    payload = message.webhook_data.merge(event: method_name)
    process_webhook_bot_event(agent_bot, payload)
  end

  def process_webhook_bot_event(agent_bot, payload)
    return if agent_bot.outgoing_url.blank?

    AgentBots::WebhookJob.perform_later(agent_bot.outgoing_url, payload, :agent_bot_webhook,
                                        secret: agent_bot.secret, delivery_id: SecureRandom.uuid)
  end
end
