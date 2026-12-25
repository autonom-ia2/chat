import { describe, it, beforeEach, afterEach, expect, vi } from 'vitest';
import {
  FUNNEL_REFRESH_DEBOUNCE_MS,
  resetFunnelRefresh,
} from 'dashboard/helper/crmFunnelRefresh';
import ActionCableConnector from '../actionCable';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import { emitter } from 'shared/helpers/mitt';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';

vi.mock('shared/helpers/mitt', () => ({
  emitter: {
    emit: vi.fn(),
  },
}));

vi.mock(
  'dashboard/routes/dashboard/crm/composables/useCrmConversationStages',
  () => ({ onCrmSubjectsChangedRemotely: vi.fn() })
);

vi.mock('dashboard/composables/useImpersonation', () => ({
  useImpersonation: () => ({
    isImpersonating: { value: false },
  }),
}));

global.chatwootConfig = {
  websocketURL: 'wss://test.chatwoot.com',
};

const mockRetryJitter = value =>
  vi.spyOn(Math, 'random').mockReturnValue(value);

describe('ActionCableConnector - Copilot Tests', () => {
  let store;
  let actionCable;
  let mockDispatch;

  beforeEach(() => {
    vi.clearAllMocks();
    mockDispatch = vi.fn();
    store = {
      $store: {
        dispatch: mockDispatch,
        getters: {
          getCurrentAccountId: 1,
          'accounts/isFeatureEnabledonAccount': vi.fn(() => true),
        },
      },
    };

    actionCable = ActionCableConnector.init(store.$store, 'test-token');
  });

  afterEach(() => {
    vi.restoreAllMocks();
    vi.clearAllTimers();
    vi.useRealTimers();
  });
  describe('copilot event handlers', () => {
    it('should register the copilot.message.created event handler', () => {
      expect(Object.keys(actionCable.events)).toContain(
        'copilot.message.created'
      );
      expect(actionCable.events['copilot.message.created']).toBe(
        actionCable.onCopilotMessageCreated
      );
    });

    it('should handle the copilot.message.created event through the ActionCable system', () => {
      const copilotData = {
        id: 2,
        content: 'This is a copilot message from ActionCable',
        conversation_id: 456,
        created_at: '2025-05-27T15:58:04-06:00',
        account_id: 1,
      };
      actionCable.onReceived({
        event: 'copilot.message.created',
        data: copilotData,
      });
      expect(mockDispatch).toHaveBeenCalledWith(
        'copilotMessages/upsert',
        copilotData
      );
    });
  });

  describe('conversas fixadas (#3363)', () => {
    const avisar = conta =>
      actionCable.onReceived({
        event: 'conversas_fixadas.mudaram',
        data: { account_id: conta },
      });

    it('relê o que a pessoa fixou; aviso de outra conta não mexe nesta', () => {
      avisar(2);
      expect(mockDispatch).not.toHaveBeenCalled();
      avisar(1);
      expect(mockDispatch).toHaveBeenCalledExactlyOnceWith(
        'conversasFixadas/ler'
      );
    });
  });

  describe('Captain Playground event handlers', () => {
    it('registers the captain.playground.response event handler', () => {
      expect(actionCable.events['captain.playground.response']).toBe(
        actionCable.onCaptainPlaygroundResponse
      );
    });

    it('emits the Playground response on the dashboard event bus', () => {
      const playgroundData = {
        account_id: 1,
        request_id: 'playground-request-1',
        response: 'Hello from Captain',
      };

      actionCable.onReceived({
        event: 'captain.playground.response',
        data: playgroundData,
      });

      expect(emitter.emit).toHaveBeenCalledWith(
        BUS_EVENTS.CAPTAIN_PLAYGROUND_RESPONSE,
        playgroundData
      );
    });
  });

  describe('monitor.updated', () => {
    it('forwards updates for the active account', () => {
      const data = { account_id: 1, monitor_id: 2, data_revision: 3 };

      actionCable.onReceived({ event: 'monitor.updated', data });

      expect(emitter.emit).toHaveBeenCalledWith(
        BUS_EVENTS.MONITOR_UPDATED,
        data
      );
    });

    it('ignores updates from another account', () => {
      actionCable.onReceived({
        event: 'monitor.updated',
        data: { account_id: 2, monitor_id: 2 },
      });

      expect(emitter.emit).not.toHaveBeenCalledWith(
        BUS_EVENTS.MONITOR_UPDATED,
        expect.anything()
      );
    });
  });

  describe('presence.update', () => {
    it('updates the work preferences of the current user', () => {
      const workPreferences = {
        accepts_conversations: true,
        accepts_calls: false,
      };

      actionCable.onReceived({
        event: 'presence.update',
        data: {
          account_id: 1,
          users: { 1: 'online' },
          contacts: {},
          work_preferences: workPreferences,
        },
      });

      expect(mockDispatch).toHaveBeenCalledWith(
        'setCurrentUserWorkPreferences',
        workPreferences
      );
    });
  });

  describe('conversation unread count event handlers', () => {
    it('should register the conversation.unread_count_changed event handler', () => {
      expect(Object.keys(actionCable.events)).toContain(
        'conversation.unread_count_changed'
      );
      expect(actionCable.events['conversation.unread_count_changed']).toBe(
        actionCable.onConversationUnreadCountChanged
      );
    });

    it('should refetch unread counts when unread count changes', () => {
      vi.useFakeTimers();
      vi.setSystemTime(new Date('2026-01-01T00:00:00Z'));
      mockRetryJitter(0.5);

      actionCable.onReceived({
        event: 'conversation.unread_count_changed',
        data: { account_id: 1 },
      });

      expect(mockDispatch).toHaveBeenCalledWith('conversationUnreadCounts/get');

      vi.advanceTimersByTime(37499);
      expect(mockDispatch).toHaveBeenCalledTimes(1);

      vi.advanceTimersByTime(1);
      expect(mockDispatch).toHaveBeenCalledTimes(2);
      expect(mockDispatch).toHaveBeenLastCalledWith(
        'conversationUnreadCounts/get'
      );
    });

    it('does not retry unread count changes when filtered counts are disabled', () => {
      vi.useFakeTimers();
      vi.setSystemTime(new Date('2026-01-01T00:00:00Z'));
      store.$store.getters[
        'accounts/isFeatureEnabledonAccount'
      ].mockImplementation(
        (_, featureFlag) =>
          featureFlag === FEATURE_FLAGS.CONVERSATION_UNREAD_COUNTS
      );

      actionCable.onReceived({
        event: 'conversation.unread_count_changed',
        data: { account_id: 1 },
      });

      expect(mockDispatch).toHaveBeenCalledTimes(1);

      vi.advanceTimersByTime(45000);
      expect(mockDispatch).toHaveBeenCalledTimes(1);
    });

    it('delays unread count refetch when a conversation is mentioned', () => {
      vi.useFakeTimers();
      vi.setSystemTime(new Date('2026-01-01T00:00:00Z'));

      const conversation = { id: 1, account_id: 1 };

      actionCable.onReceived({
        event: 'conversation.mentioned',
        data: conversation,
      });

      expect(mockDispatch).toHaveBeenCalledWith('addMentions', conversation);
      expect(mockDispatch).not.toHaveBeenCalledWith(
        'conversationUnreadCounts/get'
      );

      vi.advanceTimersByTime(4999);
      expect(mockDispatch).not.toHaveBeenCalledWith(
        'conversationUnreadCounts/get'
      );

      vi.advanceTimersByTime(1);
      expect(mockDispatch).toHaveBeenCalledWith('conversationUnreadCounts/get');
    });

    it('does not schedule mention unread count fetches when filtered counts are disabled', () => {
      vi.useFakeTimers();
      store.$store.getters[
        'accounts/isFeatureEnabledonAccount'
      ].mockImplementation(
        (_, featureFlag) =>
          featureFlag === FEATURE_FLAGS.CONVERSATION_UNREAD_COUNTS
      );

      const conversation = { id: 1, account_id: 1 };

      actionCable.onReceived({
        event: 'conversation.mentioned',
        data: conversation,
      });

      expect(mockDispatch).toHaveBeenCalledWith('addMentions', conversation);

      vi.advanceTimersByTime(45000);
      expect(mockDispatch).not.toHaveBeenCalledWith(
        'conversationUnreadCounts/get'
      );
    });

    it('retries mentioned unread counts after the backend refresh window', () => {
      vi.useFakeTimers();
      vi.setSystemTime(new Date('2026-01-01T00:00:00Z'));
      mockRetryJitter(0.5);

      actionCable.onReceived({
        event: 'conversation.mentioned',
        data: { id: 1, account_id: 1 },
      });

      const unreadCountFetches = () =>
        mockDispatch.mock.calls.filter(
          ([action]) => action === 'conversationUnreadCounts/get'
        );

      vi.advanceTimersByTime(5000);
      expect(unreadCountFetches()).toHaveLength(1);

      vi.advanceTimersByTime(32499);
      expect(unreadCountFetches()).toHaveLength(1);

      vi.advanceTimersByTime(1);
      expect(unreadCountFetches()).toHaveLength(2);
    });

    it('reschedules mentioned unread count retries for later invalidations', () => {
      vi.useFakeTimers();
      vi.setSystemTime(new Date('2026-01-01T00:00:00Z'));
      mockRetryJitter(0);

      const unreadCountFetches = () =>
        mockDispatch.mock.calls.filter(
          ([action]) => action === 'conversationUnreadCounts/get'
        );

      actionCable.onReceived({
        event: 'conversation.mentioned',
        data: { id: 1, account_id: 1 },
      });

      vi.advanceTimersByTime(5000);
      expect(unreadCountFetches()).toHaveLength(1);

      vi.advanceTimersByTime(10000);
      actionCable.onReceived({
        event: 'conversation.mentioned',
        data: { id: 1, account_id: 1 },
      });

      vi.advanceTimersByTime(5000);
      expect(unreadCountFetches()).toHaveLength(2);

      vi.advanceTimersByTime(10000);
      expect(unreadCountFetches()).toHaveLength(2);

      vi.advanceTimersByTime(15000);
      expect(unreadCountFetches()).toHaveLength(3);
    });

    it('refetches filtered unread counts after account cache invalidation', () => {
      vi.useFakeTimers();
      vi.setSystemTime(new Date('2026-01-01T00:00:00Z'));
      mockRetryJitter(0.5);

      const cacheKeys = {
        label: 'label-key',
        inbox: 'inbox-key',
        team: 'team-key',
      };
      const unreadCountFetches = () =>
        mockDispatch.mock.calls.filter(
          ([action]) => action === 'conversationUnreadCounts/get'
        );

      actionCable.onReceived({
        event: 'account.cache_invalidated',
        data: { account_id: 1, cache_keys: cacheKeys },
      });

      expect(mockDispatch).toHaveBeenCalledWith('labels/revalidate', {
        newKey: cacheKeys.label,
      });
      expect(mockDispatch).toHaveBeenCalledWith('inboxes/revalidate', {
        newKey: cacheKeys.inbox,
      });
      expect(mockDispatch).toHaveBeenCalledWith('teams/revalidate', {
        newKey: cacheKeys.team,
      });
      expect(unreadCountFetches()).toHaveLength(1);

      vi.advanceTimersByTime(37499);
      expect(unreadCountFetches()).toHaveLength(1);

      vi.advanceTimersByTime(1);
      expect(unreadCountFetches()).toHaveLength(2);
    });

    it('does not refetch unread counts after cache invalidation when filtered counts are disabled', () => {
      vi.useFakeTimers();
      store.$store.getters[
        'accounts/isFeatureEnabledonAccount'
      ].mockImplementation(
        (_, featureFlag) =>
          featureFlag === FEATURE_FLAGS.CONVERSATION_UNREAD_COUNTS
      );

      actionCable.onReceived({
        event: 'account.cache_invalidated',
        data: {
          account_id: 1,
          cache_keys: {
            label: 'label-key',
            inbox: 'inbox-key',
            team: 'team-key',
          },
        },
      });

      expect(mockDispatch).not.toHaveBeenCalledWith(
        'conversationUnreadCounts/get'
      );

      vi.advanceTimersByTime(45000);
      expect(mockDispatch).not.toHaveBeenCalledWith(
        'conversationUnreadCounts/get'
      );
    });

    it('does not refetch unread counts when unread count feature is disabled', () => {
      store.$store.getters[
        'accounts/isFeatureEnabledonAccount'
      ].mockReturnValue(false);

      actionCable.onReceived({
        event: 'conversation.unread_count_changed',
        data: { account_id: 1 },
      });

      expect(mockDispatch).not.toHaveBeenCalledWith(
        'conversationUnreadCounts/get'
      );
    });

    it('should throttle unread count refetches for repeated events', () => {
      vi.useFakeTimers();
      vi.setSystemTime(new Date('2026-01-01T00:00:00Z'));

      actionCable.onReceived({
        event: 'conversation.unread_count_changed',
        data: { account_id: 1 },
      });
      actionCable.onReceived({
        event: 'conversation.unread_count_changed',
        data: { account_id: 1 },
      });
      actionCable.onReceived({
        event: 'conversation.unread_count_changed',
        data: { account_id: 1 },
      });

      expect(mockDispatch).toHaveBeenCalledTimes(1);

      vi.advanceTimersByTime(4999);
      expect(mockDispatch).toHaveBeenCalledTimes(1);

      vi.advanceTimersByTime(1);
      expect(mockDispatch).toHaveBeenCalledTimes(2);
      expect(mockDispatch).toHaveBeenLastCalledWith(
        'conversationUnreadCounts/get'
      );
    });

    it('clears pending unread count refetch before immediate refetch', () => {
      vi.useFakeTimers();
      vi.setSystemTime(new Date('2026-01-01T00:00:00Z'));

      actionCable.onReceived({
        event: 'conversation.unread_count_changed',
        data: { account_id: 1 },
      });

      vi.advanceTimersByTime(1000);
      actionCable.onReceived({
        event: 'conversation.unread_count_changed',
        data: { account_id: 1 },
      });

      vi.setSystemTime(new Date('2026-01-01T00:00:06Z'));
      actionCable.onReceived({
        event: 'conversation.unread_count_changed',
        data: { account_id: 1 },
      });

      expect(mockDispatch).toHaveBeenCalledTimes(2);

      vi.advanceTimersByTime(4000);
      expect(mockDispatch).toHaveBeenCalledTimes(2);
    });
  });

  describe('crm kanban event handlers', () => {
    it('registers CRM card realtime events', () => {
      expect(Object.keys(actionCable.events)).toEqual(
        expect.arrayContaining([
          'crm.card.created',
          'crm.card.updated',
          'crm.card.moved',
          'crm.card.archived',
        ])
      );
    });

    it('dispatches valid CRM card events to the CRM Kanban store', () => {
      const card = {
        id: 77,
        account_id: 1,
        pipeline_id: 3,
        stage_id: 9,
        title: 'Lead realtime',
      };

      actionCable.onReceived({ event: 'crm.card.moved', data: card });

      expect(mockDispatch).toHaveBeenCalledWith(
        'crmKanban/handleRealtimeCardEvent',
        {
          event: 'crm.card.moved',
          card,
        }
      );
    });

    it('relê a conversa do card para o filtro Funil só quando o funil ou o status muda, juntando avisos (#1150)', () => {
      vi.useFakeTimers();
      resetFunnelRefresh();
      const card = (id, pipelineId, extra = {}) => ({
        id,
        account_id: 1,
        pipeline_id: pipelineId,
        status: 'open',
        conversation: { id: 500, display_id: 42 },
        ...extra,
      });
      const releituras = () =>
        mockDispatch.mock.calls.filter(
          ([acao]) => acao === 'refreshConversationFunnel'
        );

      actionCable.onReceived({ event: 'crm.card.moved', data: card(77, 3) });
      actionCable.onReceived({ event: 'crm.card.moved', data: card(77, 5) });
      actionCable.onReceived({
        event: 'crm.subjects.changed',
        data: { account_id: 1, conversation_id: 42 },
      });
      expect(releituras()).toEqual([]);
      vi.advanceTimersByTime(FUNNEL_REFRESH_DEBOUNCE_MS);
      expect(releituras()).toEqual([['refreshConversationFunnel', 42]]);

      actionCable.onReceived({
        event: 'crm.card.updated',
        data: card(77, 5, { title: 'Só o título mudou' }),
      });
      actionCable.onReceived({
        event: 'crm.card.created',
        data: card(78, 3, { conversation: null }),
      });
      actionCable.onReceived({
        event: 'crm.card.updated',
        data: card(79, 3, { account_id: 2, conversation: { display_id: 43 } }),
      });
      vi.advanceTimersByTime(FUNNEL_REFRESH_DEBOUNCE_MS);
      expect(releituras()).toHaveLength(1);

      actionCable.onReceived({
        event: 'crm.card.updated',
        data: card(77, 5, { status: 'won' }),
      });
      vi.advanceTimersByTime(FUNNEL_REFRESH_DEBOUNCE_MS);
      expect(releituras()).toHaveLength(2);
    });

    it('ignores CRM card events from another account', () => {
      actionCable.onReceived({
        event: 'crm.card.updated',
        data: { id: 77, account_id: 2 },
      });

      expect(mockDispatch).not.toHaveBeenCalledWith(
        'crmKanban/handleRealtimeCardEvent',
        expect.anything()
      );
    });
  });

  describe('prospecting lead event handlers', () => {
    it('emits the updated lead of the current account', () => {
      const data = {
        account_id: 1,
        lead: { id: 101, enrichment_status: 'completed' },
      };

      actionCable.onReceived({ event: 'prospecting.lead.updated', data });

      expect(emitter.emit).toHaveBeenCalledWith(
        BUS_EVENTS.PROSPECTING_LEAD_UPDATED,
        data
      );
    });

    it('ignores a lead from another account', () => {
      actionCable.onReceived({
        event: 'prospecting.lead.updated',
        data: { account_id: 2, lead: { id: 101 } },
      });

      expect(emitter.emit).not.toHaveBeenCalledWith(
        BUS_EVENTS.PROSPECTING_LEAD_UPDATED,
        expect.anything()
      );
    });
  });

  describe('conversas trazidas do período desconectado (#3326)', () => {
    const avisar = data =>
      actionCable.onReceived({ event: 'waha.trazida.terminou', data });

    beforeEach(() => {
      vi.useFakeTimers();
      mockRetryJitter(0.5);
    });

    it('cada tela espera um tempo sorteado, e só então relê e conta, sem som e sem criar mensagem', () => {
      const aviso = { id: 3, inbox_id: 7, situacao: 'pronta', account_id: 1 };
      avisar(aviso);
      vi.advanceTimersByTime(4999);
      expect(emitter.emit).not.toHaveBeenCalled();
      expect(mockDispatch).not.toHaveBeenCalled();
      vi.advanceTimersByTime(1);

      expect(emitter.emit.mock.calls).toEqual([
        [BUS_EVENTS.WAHA_TRAZIDA_TERMINOU, aviso],
      ]);
      expect(mockDispatch.mock.calls).toEqual([
        ['conversationUnreadCounts/get'],
      ]);
    });

    it('o aviso de outra conta não vale', () => {
      avisar({ id: 3, inbox_id: 7, account_id: 2 });
      vi.advanceTimersByTime(10000);

      expect(emitter.emit).not.toHaveBeenCalled();
      expect(mockDispatch).not.toHaveBeenCalled();
    });
  });

  it('o Guia anotou algo: avisa a lista, só da conta aberta (#4082)', () => {
    [1, 2].forEach(conta =>
      actionCable.onReceived({
        event: 'guide.memoria.updated',
        data: { account_id: conta },
      })
    );

    expect(emitter.emit.mock.calls).toEqual([
      [BUS_EVENTS.GUIDE_MEMORIA_UPDATED],
    ]);
  });

  describe('autonomia build thread updated (#1367)', () => {
    it('avisa a tela do Construtor, só da conta aberta', () => {
      actionCable.onReceived({
        event: 'autonomia.build_thread.updated',
        data: { account_id: 1, id: 7 },
      });
      actionCable.onReceived({
        event: 'autonomia.build_thread.updated',
        data: { account_id: 2, id: 8 },
      });

      expect(mockDispatch).toHaveBeenCalledTimes(1);
      expect(mockDispatch).toHaveBeenCalledWith(
        'autonomiaBuildThreads/buildThreadUpdated',
        { account_id: 1, id: 7 }
      );
    });
  });

  describe('crm subjects changed (#1145)', () => {
    it('relê os assuntos da conversa avisada, só da conta aberta', async () => {
      vi.useFakeTimers();
      resetFunnelRefresh();
      const { onCrmSubjectsChangedRemotely } = await import(
        'dashboard/routes/dashboard/crm/composables/useCrmConversationStages'
      );

      actionCable.onReceived({
        event: 'crm.subjects.changed',
        data: { account_id: 1, conversation_id: 42 },
      });
      actionCable.onReceived({
        event: 'crm.subjects.changed',
        data: { account_id: 2, conversation_id: 43 },
      });

      expect(onCrmSubjectsChangedRemotely).toHaveBeenCalledTimes(1);
      expect(onCrmSubjectsChangedRemotely).toHaveBeenCalledWith(42);
      vi.advanceTimersByTime(FUNNEL_REFRESH_DEBOUNCE_MS);
      expect(mockDispatch).toHaveBeenCalledWith(
        'refreshConversationFunnel',
        42
      );
      expect(mockDispatch).not.toHaveBeenCalledWith(
        'refreshConversationFunnel',
        43
      );
    });
  });

  describe('crm ai usage event handlers', () => {
    it('registers and emits CRM AI usage realtime events', () => {
      const usage = {
        id: 9,
        account_id: 1,
        resource: 'Assistente de respostas',
        created_at: '2026-06-28T12:01:00Z',
        total_tokens: 90,
        cost_usd: 0.01,
      };

      expect(Object.keys(actionCable.events)).toContain('crm.ai_usage.created');

      actionCable.onReceived({
        event: 'crm.ai_usage.created',
        data: usage,
      });

      expect(emitter.emit).toHaveBeenCalledWith(
        BUS_EVENTS.CRM_AI_USAGE_CREATED,
        usage
      );
    });
  });
});
