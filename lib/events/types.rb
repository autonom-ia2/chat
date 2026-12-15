# frozen_string_literal: true

module Events::Types
  ### Installation Events ###
  # account events
  ACCOUNT_CREATED = 'account.created'
  ACCOUNT_CACHE_INVALIDATED = 'account.cache_invalidated'

  #### Account Events ###
  # campaign events
  CAMPAIGN_TRIGGERED = 'campaign.triggered'

  # channel events
  WEBWIDGET_TRIGGERED = 'webwidget.triggered'

  # conversation events
  CONVERSATION_CREATED = 'conversation.created'
  CONVERSATION_UPDATED = 'conversation.updated'
  CONVERSATION_DELETED = 'conversation.deleted'
  CONVERSATION_READ = 'conversation.read'
  CONVERSATION_BOT_HANDOFF = 'conversation.bot_handoff'
  # FIXME: deprecate the opened and resolved events in future in favor of status changed event.
  CONVERSATION_OPENED = 'conversation.opened'
  CONVERSATION_RESOLVED = 'conversation.resolved'
  CAPTAIN_CONVERSATION_HANDED_OFF = 'captain.conversation.handed_off'
  CAPTAIN_CONVERSATION_RESOLVED = 'captain.conversation.resolved'
  CAPTAIN_RESPONSE_COMPLETED = 'captain.response.completed'
  CAPTAIN_RESPONSE_FAILED = 'captain.response.failed'

  CONVERSATION_STATUS_CHANGED = 'conversation.status_changed'
  CONVERSATION_CONTACT_CHANGED = 'conversation.contact_changed'
  CONVERSATION_UNREAD_COUNT_CHANGED = 'conversation.unread_count_changed'
  ASSIGNEE_CHANGED = 'assignee.changed'
  TEAM_CHANGED = 'team.changed'
  CONVERSATION_TYPING_ON = 'conversation.typing_on'
  CONVERSATION_TYPING_OFF = 'conversation.typing_off'
  CONVERSATION_MENTIONED = 'conversation.mentioned'

  # message events
  MESSAGE_CREATED = 'message.created'
  FIRST_REPLY_CREATED = 'first.reply.created'
  REPLY_CREATED = 'reply.created'
  MESSAGE_UPDATED = 'message.updated'

  # contact events
  CONTACT_CREATED = 'contact.created'
  CONTACT_UPDATED = 'contact.updated'
  CONTACT_MERGED = 'contact.merged'
  CONTACT_DELETED = 'contact.deleted'

  # contact events
  INBOX_CREATED = 'inbox.created'
  INBOX_UPDATED = 'inbox.updated'

  # help center article events
  ARTICLE_CREATED = 'article.created'
  ARTICLE_UPDATED = 'article.updated'
  ARTICLE_DELETED = 'article.deleted'

  # notification events
  NOTIFICATION_CREATED = 'notification.created'
  NOTIFICATION_DELETED = 'notification.deleted'
  NOTIFICATION_UPDATED = 'notification.updated'

  # agent events
  AGENT_ADDED = 'agent.added'
  AGENT_REMOVED = 'agent.removed'

  # copilot events
  COPILOT_MESSAGE_CREATED = 'copilot.message.created'

  # crm events
  CRM_CARD_CREATED = 'crm.card.created'
  CRM_CARD_UPDATED = 'crm.card.updated'
  CRM_CARD_MOVED = 'crm.card.moved'
  CRM_CARD_WON = 'crm.card.won'
  CRM_CARD_LOST = 'crm.card.lost'
  # funil que não conta como venda (#1144) fecha como resolvido ou cancelado
  CRM_CARD_RESOLVED = 'crm.card.resolved'
  CRM_CARD_CANCELLED = 'crm.card.cancelled'
  CRM_CARD_REOPENED = 'crm.card.reopened'
  CRM_CARD_ARCHIVED = 'crm.card.archived'
  CRM_FOLLOW_UP_DUE = 'crm.follow_up.due'
  # reunião do card marcada, remarcada ou cancelada (#2499, G12): só a Automação livre ouve; os webhooks não recebem
  CRM_MEETING_SCHEDULED = 'crm.meeting.scheduled'
  CRM_MEETING_RESCHEDULED = 'crm.meeting.rescheduled'
  CRM_MEETING_CANCELED = 'crm.meeting.canceled'
  # o primeiro "Aconteceu" da reunião do card (G56): também só a Automação livre ouve
  CRM_MEETING_OUTCOME_RECORDED = 'crm.meeting.outcome_recorded'
  # leitura do gasto de hoje dos anúncios da Meta terminou (#1073) — a tela troca os números
  CRM_META_ADS_INSIGHTS_UPDATED = 'crm.meta_ads.insights_updated'
  # comentário novo num post da Meta, Instagram (#2196) ou Página (#2197), para quem cuida dos comentários (#2212).
  # Payload só com ids (#2327): network, account_id, inbox_id, instagram_id|page_id, media_id|post_id, ad_id, comment_id,
  # parent_id, from_id, created_time. O texto e o nome de quem comentou ficam fora (o payload vai aos argumentos do
  # EventDispatcherJob, no Redis e no log): quem consome lê na Graph. Ninguém grava o comentário (dado de terceiro).
  META_ADS_COMMENT_RECEIVED = 'meta_ads.comment_received'

  # geração de e-mail por IA (assíncrona) concluída/falhou — toast + selo na lista
  EMAIL_CAMPAIGN_AI_READY = 'email_campaign.ai.ready'
  EMAIL_CAMPAIGN_AI_FAILED = 'email_campaign.ai.failed'

  # lead da Prospecção mudou no servidor (enriquecimento, WhatsApp, varredor): o card e o painel se atualizam sozinhos
  PROSPECTING_LEAD_UPDATED = 'prospecting.lead.updated'
  # as conversas do período em que o WhatsApp ficou desconectado chegaram (#3326): a lista e a conversa aberta se releem
  WAHA_TRAZIDA_TERMINOU = 'waha.trazida.terminou'
  # A ligação na conversa (#3637, item 2; Call::Eventos): o cliente ligou, ninguém atendeu, e o resumo da ligação ficou
  # pronto. Uma vez por ligação e por tipo (a marca é de Call::Eventos, antes do despacho). Ouvem a Automação livre
  # (gatilhos) e o CRM (reavalia o card); o `ligacao.encerrada_com_resumo` também vai ao webhook da conta que marcar
  # `call_summary_ready` (#3641, só o resumo, sem as falas). Quem mais precisar do fato ouve estes mesmos eventos no
  # seu listener, sem criar outro "ligação terminou".
  # Payload: `call`.
  LIGACAO_RECEBIDA = 'ligacao.recebida'
  LIGACAO_PERDIDA = 'ligacao.perdida'
  LIGACAO_ENCERRADA_COM_RESUMO = 'ligacao.encerrada_com_resumo'
  COPILOT_MESSAGE_UPDATED = 'copilot.message.updated'
end
