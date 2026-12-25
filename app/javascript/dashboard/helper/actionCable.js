import AuthAPI from '../api/auth';
import BaseActionCableConnector from '../../shared/helpers/BaseActionCableConnector';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import { emitter } from 'shared/helpers/mitt';
import { useImpersonation } from 'dashboard/composables/useImpersonation';
import { useCallsStore } from 'dashboard/stores/calls';
import { useEscutaStore } from 'dashboard/stores/escuta';
import {
  PROVEDOR_WAHA,
  useLigacoesWahaStore,
} from 'dashboard/stores/ligacoesWaha';
import {
  applyOutboundAnswer,
  armOutboundRecorder,
  handleWhatsappRemoteEnd,
  isLocalWhatsappCall,
} from 'dashboard/composables/useWhatsappCallSession';
import { VOICE_CALL_PROVIDERS } from 'dashboard/helper/inbox';
import { markCallDismissed, isLocalCall } from 'dashboard/helper/voice';
import { VOICE_CALL_DIRECTION } from 'dashboard/components-next/message/constants';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import { onCrmSubjectsChangedRemotely } from 'dashboard/routes/dashboard/crm/composables/useCrmConversationStages';
import {
  cardFunnelChanged,
  scheduleFunnelRefresh,
} from 'dashboard/helper/crmFunnelRefresh';

const { isImpersonating } = useImpersonation();
const UNREAD_COUNTS_REFETCH_THROTTLE_MS = 5000;
const FILTERED_UNREAD_COUNTS_REFRESH_RETRY_MS = 30000;
const RELER_TRAZIDA_EM_ATE_MS = 10000;
const FILTERED_UNREAD_COUNTS_REFRESH_RETRY_JITTER_MS = 15000;
const MENTION_UNREAD_COUNTS_REFETCH_DELAY_MS =
  UNREAD_COUNTS_REFETCH_THROTTLE_MS;
let dashboardAudioNotificationHelperPromise;

const loadDashboardAudioNotificationHelper = () => {
  if (!dashboardAudioNotificationHelperPromise) {
    dashboardAudioNotificationHelperPromise = import(
      './AudioAlerts/DashboardAudioNotificationHelper'
    )
      .then(({ default: helper }) => helper)
      .catch(error => {
        dashboardAudioNotificationHelperPromise = null;
        throw error;
      });
  }

  return dashboardAudioNotificationHelperPromise;
};

const getFilteredUnreadCountsRefreshRetryDelay = () =>
  FILTERED_UNREAD_COUNTS_REFRESH_RETRY_MS +
  Math.random() * FILTERED_UNREAD_COUNTS_REFRESH_RETRY_JITTER_MS;

class ActionCableConnector extends BaseActionCableConnector {
  constructor(app, pubsubToken) {
    const { websocketURL = '' } = window.chatwootConfig || {};
    super(app, pubsubToken, websocketURL);
    this.CancelTyping = [];
    this.lastUnreadCountsFetchAt = null;
    this.unreadCountsFetchTimer = null;
    this.mentionUnreadCountsFetchTimer = null;
    this.mentionUnreadCountsRetryTimer = null;
    this.filteredUnreadCountsRetryTimer = null;
    this.events = {
      'monitor.updated': this.onMonitorUpdated,
      'message.created': this.onMessageCreated,
      'message.updated': this.onMessageUpdated,
      'conversation.created': this.onConversationCreated,
      'conversation.status_changed': this.onStatusChange,
      'user:logout': this.onLogout,
      'page:reload': this.onReload,
      'assignee.changed': this.onAssigneeChanged,
      'conversation.typing_on': this.onTypingOn,
      'conversation.typing_off': this.onTypingOff,
      'conversation.contact_changed': this.onConversationContactChange,
      'presence.update': this.onPresenceUpdate,
      'contact.deleted': this.onContactDelete,
      'contact.updated': this.onContactUpdate,
      'conversation.mentioned': this.onConversationMentioned,
      'notification.created': this.onNotificationCreated,
      'notification.deleted': this.onNotificationDeleted,
      'notification.updated': this.onNotificationUpdated,
      'conversation.read': this.onConversationRead,
      'conversation.updated': this.onConversationUpdated,
      'conversation.access_revoked': this.onConversationAccessRevoked,
      'conversas_fixadas.mudaram': this.onConversasFixadasMudaram,
      'conversation.unread_count_changed':
        this.onConversationUnreadCountChanged,
      'account.cache_invalidated': this.onCacheInvalidate,
      'account.enrichment_completed': this.onEnrichmentCompleted,
      'account.billing_updated': this.onBillingUpdated,
      'copilot.message.created': this.onCopilotMessageCreated,
      // The store upserts by ID, so an updated approval card replaces the old one.
      'copilot.message.updated': this.onCopilotMessageCreated,
      'captain.playground.response': this.onCaptainPlaygroundResponse,
      'voice_call.incoming': this.onVoiceCallIncoming,
      'voice_call.accepted': this.onVoiceCallAccepted,
      'voice_call.outbound_connected': this.onVoiceCallOutboundConnected,
      'voice_call.outbound_accepted': this.onVoiceCallOutboundAccepted,
      'voice_call.ended': this.onVoiceCallEnded,
      'voice_call.fala': this.onVoiceCallFala,
      'voice_call.agente_vai_atender': this.onVoiceCallAgenteVaiAtender,
      'voice_call.passagem': this.onVoiceCallPassagem,
      'voice_call.ouvintes': this.onVoiceCallOuvintes,
      'crm.card.created': data =>
        this.onCrmCardChanged('crm.card.created', data),
      'crm.card.updated': data =>
        this.onCrmCardChanged('crm.card.updated', data),
      'crm.card.moved': data => this.onCrmCardChanged('crm.card.moved', data),
      'crm.card.archived': data =>
        this.onCrmCardChanged('crm.card.archived', data),
      'crm.subjects.changed': this.onCrmSubjectsChanged,
      'crm.follow_up.due': this.onCrmFollowUpDue,
      'crm.meta_ads.insights_updated': this.onCrmMetaAdsInsightsUpdated,
      'crm.ai_usage.created': this.onCrmAiUsageCreated,
      'email_campaign.ai.ready': this.onEmailCampaignAiReady,
      'email_campaign.ai.failed': this.onEmailCampaignAiFailed,
      'prospecting.lead.updated': this.onProspectingLeadUpdated,
      'waha.trazida.terminou': this.onWahaTrazidaTerminou,
      'guide.aviso.created': this.onGuideAvisoCreated,
      'guide.pedido.andamento': this.onGuidePedidoAndamento,
      'guide.memoria.updated': this.onGuideMemoriaUpdated,
      'autonomia.build_thread.updated': this.onAutonomiaBuildThreadUpdated,
    };
  }

  // eslint-disable-next-line class-methods-use-this
  onReconnect = () => {
    emitter.emit(BUS_EVENTS.WEBSOCKET_RECONNECT);
  };

  // eslint-disable-next-line class-methods-use-this
  onMonitorUpdated = data => {
    emitter.emit(BUS_EVENTS.MONITOR_UPDATED, data);
  };

  // eslint-disable-next-line class-methods-use-this
  onDisconnected = () => {
    emitter.emit(BUS_EVENTS.WEBSOCKET_DISCONNECT);
  };

  isAValidEvent = data => {
    return this.app.$store.getters.getCurrentAccountId === data.account_id;
  };

  onMessageUpdated = data => {
    this.app.$store.dispatch('updateMessage', data);
  };

  onPresenceUpdate = data => {
    if (isImpersonating.value) return;
    this.app.$store.dispatch('contacts/updatePresence', data.contacts);
    this.app.$store.dispatch('agents/updatePresence', data.users);
    this.app.$store.dispatch('setCurrentUserAvailability', data.users);
    this.app.$store.dispatch(
      'setCurrentUserWorkPreferences',
      data.work_preferences
    );
  };

  onConversationContactChange = payload => {
    const { meta = {}, id: conversationId } = payload;
    const { sender } = meta || {};
    if (conversationId) {
      this.app.$store.dispatch('updateConversationContact', {
        conversationId,
        ...sender,
      });
    }
  };

  onAssigneeChanged = payload => {
    const { id } = payload;
    if (id) {
      this.app.$store.dispatch('updateConversation', payload);
    }
    this.fetchConversationStats();
  };

  onConversationCreated = data => {
    this.app.$store.dispatch('addConversation', data);
    this.fetchConversationStats();
  };

  onConversationRead = data => {
    this.app.$store.dispatch('updateConversation', data);
  };

  // eslint-disable-next-line class-methods-use-this
  onLogout = () => AuthAPI.logout();

  onMessageCreated = data => {
    const {
      conversation: { last_activity_at: lastActivityAt },
      conversation_id: conversationId,
    } = data;
    loadDashboardAudioNotificationHelper()
      .then(helper => helper.onNewMessage(data))
      .catch(() => {});
    this.app.$store.dispatch('addMessage', data);
    this.app.$store.dispatch('updateConversationLastActivity', {
      lastActivityAt,
      conversationId,
    });
    // #1988: quem não depende da lista de conversas (a gaveta "Enviar mensagem") ouve aqui.
    emitter.emit(BUS_EVENTS.MENSAGEM_AO_VIVO, data);
  };

  // eslint-disable-next-line class-methods-use-this
  onReload = () => window.location.reload();

  onStatusChange = data => {
    this.app.$store.dispatch('updateConversation', data);
    this.fetchConversationStats();
  };

  onConversationUpdated = data => {
    this.app.$store.dispatch('updateConversation', data);
    this.fetchConversationStats();
  };

  // Acesso por funil (#1148): o card mudou de funil e a pessoa deixou de ver a conversa.
  onConversationAccessRevoked = ({ id }) => {
    this.app.$store.dispatch('removeConversationLocally', id);
  };

  // #3363: a própria pessoa fixou ou desafixou, aqui ou em outra tela.
  onConversasFixadasMudaram = data => {
    if (!this.isAValidEvent(data)) return;
    this.app.$store.dispatch('conversasFixadas/ler');
  };

  onConversationUnreadCountChanged = () => {
    this.refreshConversationUnreadCountsWithFilteredRetry();
  };

  refreshConversationUnreadCountsWithFilteredRetry = () => {
    this.throttledFetchConversationUnreadCounts();
    this.scheduleFilteredUnreadCountsRetry();
  };

  throttledFetchConversationUnreadCounts = () => {
    const now = Date.now();
    const elapsedTime = now - this.lastUnreadCountsFetchAt;

    if (
      this.lastUnreadCountsFetchAt === null ||
      elapsedTime >= UNREAD_COUNTS_REFETCH_THROTTLE_MS
    ) {
      this.clearUnreadCountsFetchTimer();
      this.fetchConversationUnreadCounts();
      return;
    }

    if (this.unreadCountsFetchTimer) return;

    this.unreadCountsFetchTimer = setTimeout(() => {
      this.unreadCountsFetchTimer = null;
      this.fetchConversationUnreadCounts();
    }, UNREAD_COUNTS_REFETCH_THROTTLE_MS - elapsedTime);
  };

  clearUnreadCountsFetchTimer = () => {
    if (!this.unreadCountsFetchTimer) return;

    clearTimeout(this.unreadCountsFetchTimer);
    this.unreadCountsFetchTimer = null;
  };

  scheduleMentionUnreadCountsFetch = () => {
    if (!this.isFilteredUnreadCountsEnabled()) return;

    // Mention invalidation runs through the async dispatcher, and stale snapshots
    // can be served until the filtered-count backend refresh window opens.
    this.scheduleUnreadCountsFetchAfter(
      'mentionUnreadCountsFetchTimer',
      MENTION_UNREAD_COUNTS_REFETCH_DELAY_MS
    );
    this.scheduleUnreadCountsFetchAfter(
      'mentionUnreadCountsRetryTimer',
      getFilteredUnreadCountsRefreshRetryDelay(),
      { reset: true }
    );
  };

  scheduleFilteredUnreadCountsRetry = () => {
    if (!this.isFilteredUnreadCountsEnabled()) return;

    // Filtered snapshots can intentionally stay stale until the backend
    // refresh window opens.
    this.scheduleUnreadCountsFetchAfter(
      'filteredUnreadCountsRetryTimer',
      getFilteredUnreadCountsRefreshRetryDelay(),
      { reset: true }
    );
  };

  scheduleUnreadCountsFetchAfter = (
    timerName,
    delay,
    { reset = false } = {}
  ) => {
    if (this[timerName]) {
      if (!reset) return;

      clearTimeout(this[timerName]);
    }

    this[timerName] = setTimeout(() => {
      this[timerName] = null;
      this.throttledFetchConversationUnreadCounts();
    }, delay);
  };

  fetchConversationUnreadCounts = () => {
    if (!this.isConversationUnreadCountsEnabled()) return;

    this.lastUnreadCountsFetchAt = Date.now();
    this.app.$store.dispatch('conversationUnreadCounts/get');
  };

  isConversationUnreadCountsEnabled = () => {
    const accountId = this.app.$store.getters.getCurrentAccountId;
    const isFeatureEnabled =
      this.app.$store.getters['accounts/isFeatureEnabledonAccount'];

    return isFeatureEnabled?.(
      accountId,
      FEATURE_FLAGS.CONVERSATION_UNREAD_COUNTS
    );
  };

  isFilteredUnreadCountsEnabled = () => {
    const accountId = this.app.$store.getters.getCurrentAccountId;
    const isFeatureEnabled =
      this.app.$store.getters['accounts/isFeatureEnabledonAccount'];

    return (
      isFeatureEnabled?.(accountId, FEATURE_FLAGS.CONVERSATION_UNREAD_COUNTS) &&
      isFeatureEnabled?.(accountId, FEATURE_FLAGS.UNREAD_COUNT_FOR_FILTERS)
    );
  };

  onTypingOn = ({ conversation, user }) => {
    const conversationId = conversation.id;

    this.clearTimer(conversationId);
    this.app.$store.dispatch('conversationTypingStatus/create', {
      conversationId,
      user,
    });
    this.initTimer({ conversation, user });
  };

  onTypingOff = ({ conversation, user }) => {
    const conversationId = conversation.id;

    this.clearTimer(conversationId);
    this.app.$store.dispatch('conversationTypingStatus/destroy', {
      conversationId,
      user,
    });
  };

  onConversationMentioned = data => {
    this.app.$store.dispatch('addMentions', data);
    this.scheduleMentionUnreadCountsFetch();
  };

  clearTimer = conversationId => {
    const timerEvent = this.CancelTyping[conversationId];

    if (timerEvent) {
      clearTimeout(timerEvent);
      this.CancelTyping[conversationId] = null;
    }
  };

  initTimer = ({ conversation, user }) => {
    const conversationId = conversation.id;
    // Turn off typing automatically after 30 seconds
    this.CancelTyping[conversationId] = setTimeout(() => {
      this.onTypingOff({ conversation, user });
    }, 30000);
  };

  // eslint-disable-next-line class-methods-use-this
  fetchConversationStats = () => {
    emitter.emit('fetch_conversation_stats');
  };

  onContactDelete = data => {
    this.app.$store.dispatch(
      'contacts/deleteContactThroughConversations',
      data.id
    );
    this.fetchConversationStats();
  };

  onContactUpdate = data => {
    this.app.$store.dispatch('contacts/updateContact', data);
    // Selo "Cliente" nos cards do CRM já carregados (#1258).
    this.app.$store.dispatch('crmKanban/syncCardContact', data);
  };

  onNotificationCreated = data => {
    this.app.$store.dispatch('notifications/addNotification', data);
  };

  onNotificationDeleted = data => {
    this.app.$store.dispatch('notifications/deleteNotification', data);
  };

  onNotificationUpdated = data => {
    this.app.$store.dispatch('notifications/updateNotification', data);
  };

  onCopilotMessageCreated = data => {
    this.app.$store.dispatch('copilotMessages/upsert', data);
  };

  // #935 — a bolinha do Guia conta o aviso novo sem recarregar a página.
  onGuideAvisoCreated = data => {
    if (!this.isAValidEvent(data)) return;
    emitter.emit(BUS_EVENTS.GUIDE_AVISO_CREATED, data);
  };

  // #4083 — o que o Guia está fazendo e já escreveu, enquanto ele trabalha.
  onGuidePedidoAndamento = data => {
    if (!this.isAValidEvent(data)) return;
    emitter.emit(BUS_EVENTS.GUIDE_PEDIDO_ANDAMENTO, data);
  };

  // #4082 — o Guia anotou algo em segundo plano: a lista aberta se atualiza.
  onGuideMemoriaUpdated = data => {
    if (!this.isAValidEvent(data)) return;
    emitter.emit(BUS_EVENTS.GUIDE_MEMORIA_UPDATED);
  };

  // #1367 — o turno do Construtor terminou: a tela busca a conversa na hora.
  onAutonomiaBuildThreadUpdated = data => {
    if (!this.isAValidEvent(data)) return;

    this.app.$store.dispatch('autonomiaBuildThreads/buildThreadUpdated', data);
  };

  // eslint-disable-next-line class-methods-use-this
  onCaptainPlaygroundResponse = data => {
    emitter.emit(BUS_EVENTS.CAPTAIN_PLAYGROUND_RESPONSE, data);
  };

  onEnrichmentCompleted = () => {
    this.app.$store.dispatch('accounts/get', { silent: true });
  };

  onCrmCardChanged = (event, data) => {
    this.app.$store.dispatch('crmKanban/handleRealtimeCardEvent', {
      event,
      card: data,
    });
    // O card mudou de funil ou de status: a conversa na lista filtrada por funil confere de novo (#1150).
    if (!this.isAValidEvent(data) || !data.conversation?.display_id) return;
    if (!cardFunnelChanged(data)) return;
    scheduleFunnelRefresh(
      this.app.$store.dispatch,
      data.conversation.display_id
    );
  };

  // Multifunil (#1145): a IA mudou os assuntos de uma conversa (criou, deu nome, trocou o atual ou sugeriu).
  onCrmSubjectsChanged = data => {
    if (!this.isAValidEvent(data)) return;

    onCrmSubjectsChangedRemotely(data.conversation_id);
    scheduleFunnelRefresh(this.app.$store.dispatch, data.conversation_id);
  };

  onCrmFollowUpDue = data => {
    if (!this.isAValidEvent(data)) return;

    emitter.emit(BUS_EVENTS.CRM_FOLLOW_UP_DUE, data);
  };

  onCrmMetaAdsInsightsUpdated = data => {
    if (!this.isAValidEvent(data)) return;

    emitter.emit(BUS_EVENTS.CRM_META_ADS_INSIGHTS_UPDATED, data);
  };

  onCrmAiUsageCreated = data => {
    if (!this.isAValidEvent(data)) return;

    emitter.emit(BUS_EVENTS.CRM_AI_USAGE_CREATED, data);
  };

  // The page refreshes with its local filter; the global toast shares these events.
  onEmailCampaignAiReady = data => {
    if (!this.isAValidEvent(data)) return;

    emitter.emit(BUS_EVENTS.EMAIL_CAMPAIGN_AI_READY, data);
  };

  onEmailCampaignAiFailed = data => {
    if (!this.isAValidEvent(data)) return;

    emitter.emit(BUS_EVENTS.EMAIL_CAMPAIGN_AI_FAILED, data);
  };

  // Enriquecimento e WhatsApp rodam em fila no servidor; a tela de busca e a de
  // listas trocam o lead que chega aqui (#678).
  onProspectingLeadUpdated = data => {
    if (!this.isAValidEvent(data)) return;

    emitter.emit(BUS_EVENTS.PROSPECTING_LEAD_UPDATED, data);
  };

  // #3326: as conversas do período desconectado chegaram, sem aviso de cada mensagem. O aviso chega a todas as telas da conta no
  // mesmo instante: cada uma relê num momento diferente, para não ocupar o servidor todas juntas. Quem relê é o ReconnectService.
  onWahaTrazidaTerminou = data => {
    setTimeout(() => {
      if (!this.isAValidEvent(data)) return;

      emitter.emit(BUS_EVENTS.WAHA_TRAZIDA_TERMINOU, data);
      this.refreshConversationUnreadCountsWithFilteredRetry();
    }, Math.random() * RELER_TRAZIDA_EM_ATE_MS);
  };

  onBillingUpdated = data => {
    this.app.$store.dispatch('accounts/get', {
      accountId: data.account_id,
      silent: true,
    });
  };

  onCacheInvalidate = data => {
    const keys = data.cache_keys;
    this.app.$store.dispatch('labels/revalidate', { newKey: keys.label });
    this.app.$store.dispatch('inboxes/revalidate', { newKey: keys.inbox });
    this.app.$store.dispatch('teams/revalidate', { newKey: keys.team });
    this.app.$store.dispatch('revalidateCannedResponses', {
      newKey: keys.canned_response,
    });

    if (this.isFilteredUnreadCountsEnabled()) {
      // Inbox/team/label visibility changes can change the accessible set used
      // by filtered unread counts even when no conversation row changes.
      this.refreshConversationUnreadCountsWithFilteredRetry();
    }
  };

  onVoiceCallIncoming = data => {
    if (
      ![VOICE_CALL_PROVIDERS.WHATSAPP, PROVEDOR_WAHA].includes(data?.provider)
    )
      return;
    // Defense in depth: the server already filters to online agent streams that
    // take calls, but if anything ever broadcasts to a broader stream (e.g.
    // account-wide), an agent who is not online or has turned calls off
    // shouldn't ring.
    if (!this.app.$store.getters.getCurrentUserReceivesCalls) return;
    // Caixa WAHA (#3502): o cartão próprio, com o áudio pelo motor.
    if (data.provider === PROVEDOR_WAHA) {
      useLigacoesWahaStore().tocou(data);
      return;
    }

    useCallsStore().addCall({
      callSid: data.call_id,
      callId: data.id,
      conversationId: data.conversation_id,
      inboxId: data.inbox_id,
      callDirection: VOICE_CALL_DIRECTION.INBOUND,
      provider: VOICE_CALL_PROVIDERS.WHATSAPP,
      sdpOffer: data.sdp_offer,
      iceServers: data.ice_servers,
      recordingEnabled: data.recording_enabled !== false,
      caller: data.caller,
    });
  };

  // Inbound call accepted (in this tab or a sibling tab/window on the same
  // account, on either provider). Broadcast is account-wide, so drop the
  // ringing card everywhere except the tab that actually owns the now-active
  // call — removing an active call here would tear down its live WebRTC
  // session. Check isLocalWhatsappCall/isLocalCall (both set synchronously
  // before their respective accept/join API calls) rather than the store's
  // isActive flag, which this tab may not have set yet.
  // Mark dismissed regardless of locality: the ringing message.created for
  // this call is queued through ActionCableBroadcastJob and can still be
  // delivered after this (synchronous) broadcast, which would otherwise
  // re-add the call as ringing once it finally arrives.
  // eslint-disable-next-line class-methods-use-this
  onVoiceCallAccepted = data => {
    if (!data?.provider) return;
    if (data.provider === PROVEDOR_WAHA) {
      useLigacoesWahaStore().atendida(
        data,
        this.app.$store.getters.getCurrentUserID
      );
      return;
    }
    markCallDismissed(data.call_id);
    const isLocal =
      data.provider === VOICE_CALL_PROVIDERS.WHATSAPP
        ? isLocalWhatsappCall(data.id)
        : isLocalCall(data.call_id);
    if (isLocal) return;
    useCallsStore().removeCall(data.call_id);
  };

  // `connect` is the WebRTC tunnel-ready signal (fires ~20s before pickup
  // for outbound). Apply the SDP answer so the handshake completes during
  // ringing, but stay non-active until `outbound_accepted` arrives.
  // eslint-disable-next-line class-methods-use-this
  onVoiceCallOutboundConnected = async data => {
    if (data?.provider !== VOICE_CALL_PROVIDERS.WHATSAPP || !data.sdp_answer)
      return;
    // Account-wide broadcast that can arrive before /initiate sets this tab's
    // call id. applyOutboundAnswer filters foreign calls and buffers the answer
    // until the id is known, so we must not drop it here on a null activeCallId.
    try {
      await applyOutboundAnswer(data.id, data.sdp_answer);
    } catch (_) {
      /* noop */
    }
  };

  // Real pickup signal — Meta sends status=ACCEPTED on the call when the
  // contact answers. Flip active (timer starts) and arm the recorder.
  // eslint-disable-next-line class-methods-use-this
  onVoiceCallOutboundAccepted = data => {
    if (data?.provider !== VOICE_CALL_PROVIDERS.WHATSAPP) return;
    const store = useCallsStore();
    if (!store.calls.some(c => c.callSid === data.call_id)) return;
    store.setCallActive(data.call_id);
    armOutboundRecorder();
  };

  // #3530: o que a agente de IA e o cliente disseram, para a linha da ligação na conversa.
  // eslint-disable-next-line class-methods-use-this
  onVoiceCallFala = data => {
    if (data?.provider !== PROVEDOR_WAHA) return;
    useLigacoesWahaStore().fala(data);
  };

  // #3530: o cartão que toca conta os toques até a agente de IA atender.
  // eslint-disable-next-line class-methods-use-this
  onVoiceCallAgenteVaiAtender = data => {
    if (data?.provider !== PROVEDOR_WAHA) return;
    useLigacoesWahaStore().agenteVaiAtender(data);
  };

  // Passar a ligação da caixa WAHA para um colega (#3512): só para quem participa da passagem.
  // eslint-disable-next-line class-methods-use-this
  onVoiceCallPassagem = data => {
    if (data?.provider !== PROVEDOR_WAHA) return;
    useLigacoesWahaStore().passagem(data);
  };

  // #3890: quem está ouvindo a ligação, para o cartão de quem atende e a faixa "Em ligação agora".
  // eslint-disable-next-line class-methods-use-this
  onVoiceCallOuvintes = data => {
    if (!['waha', 'whatsapp'].includes(data?.provider)) return;
    useLigacoesWahaStore().ouvintes(data);
    useEscutaStore().ouvintesMudaram(data);
  };

  // eslint-disable-next-line class-methods-use-this
  onVoiceCallEnded = async data => {
    if (data?.provider === PROVEDOR_WAHA) {
      useLigacoesWahaStore().terminou(data);
      return;
    }
    if (!Object.values(VOICE_CALL_PROVIDERS).includes(data?.provider)) return;
    // A still-queued ringing message.created (see onVoiceCallAccepted) must not
    // resurrect a call that has already ended.
    markCallDismissed(data.call_id);
    // The store entry should always be removed for this account-wide broadcast,
    // but the WebRTC/recorder teardown must only run for the call this tab owns
    // — otherwise an unrelated agent's call ending would stop this tab's
    // recorder and upload its chunks against the wrong call id. For Twilio,
    // removeCall's own isActive check already scopes teardown to the owning
    // tab (via TwilioVoiceClient.endClientCall in teardownByProvider), so no
    // extra guard is needed here — only WhatsApp's recorder upload must be
    // awaited before the store entry (and its in-memory chunks) is wiped.
    if (
      data.provider === VOICE_CALL_PROVIDERS.WHATSAPP &&
      isLocalWhatsappCall(data.id)
    ) {
      // Await upload before removeCall — the store's sync teardown would otherwise
      // wipe the recorder chunks before they reach the server.
      try {
        await handleWhatsappRemoteEnd(data.id);
      } catch (_) {
        /* noop */
      }
    }
    useCallsStore().removeCall(data.call_id);
  };
}

export default {
  init(store, pubsubToken) {
    return new ActionCableConnector({ $store: store }, pubsubToken);
  },
};
