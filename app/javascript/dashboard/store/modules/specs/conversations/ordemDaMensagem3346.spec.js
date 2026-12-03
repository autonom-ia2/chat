import { createStore } from 'vuex';
import conversations from '../../conversations';
import { getLastMessage } from 'dashboard/helper/conversationHelper';
import MessageApi from 'dashboard/api/inbox/message';

vi.mock('shared/helpers/mitt', () => ({
  emitter: { emit: vi.fn(), on: vi.fn(), off: vi.fn() },
}));
vi.mock('dashboard/api/inbox/message', () => ({
  default: { url: '/mensagens', create: vi.fn(), getPreviousMessages: vi.fn() },
}));

import { emitter } from 'shared/helpers/mitt';

const CONVERSA = 7;

// O aviso em tempo real: a mensagem inteira, com o contador de não lidas do momento.
const mensagem = (id, extra = {}) => ({
  id,
  conversation_id: CONVERSA,
  content: `mensagem ${id}`,
  message_type: 1,
  content_type: 'text',
  status: 'sent',
  created_at: 1000 + id * 10,
  conversation: { unread_count: 0 },
  ...extra,
});

const montar = ({ mensagens, aberta = false, ...conversa }) =>
  createStore({
    modules: {
      conversations: {
        ...conversations,
        actions: {
          ...conversations.actions,
          autoTranslateMessages: () => {},
        },
        state: {
          ...conversations.state,
          allConversations: [
            {
              id: CONVERSA,
              messages: mensagens,
              timestamp: mensagens.at(-1)?.created_at ?? 1000,
              unread_count: 3,
              meta: {},
              ...conversa,
            },
          ],
          selectedChatId: aberta ? CONVERSA : null,
          attachments: {},
          syncConversationsMessages: {},
        },
      },
      conversationMetadata: {
        namespaced: true,
        mutations: { SET_CONVERSATION_METADATA: () => {} },
      },
    },
    getters: { getCurrentUserID: () => 1 },
  });

const conversaDe = store => store.state.conversations.allConversations[0];
const idsDe = store => conversaDe(store).messages.map(({ id }) => id);

describe('ordem das mensagens quando chega uma atualização (#3346)', () => {
  beforeEach(() => vi.clearAllMocks());

  describe('o que já funcionava e continua', () => {
    it.each([
      ['tique', { status: 'read' }],
      ['edição', { content: 'texto corrigido' }],
      ['reação', { content_attributes: { reactions: [{ emoji: '👍' }] } }],
      ['apagada', { content_attributes: { deleted: true } }],
      ['transcrição', { attachments: [{ id: 1, transcribed_text: 'oi' }] }],
    ])('mostra na hora a atualização da mensagem na memória: %s', (_, muda) => {
      const store = montar({
        mensagens: [mensagem(1), mensagem(2), mensagem(3)],
        aberta: true,
      });
      store.dispatch('updateMessage', mensagem(2, muda));

      expect(idsDe(store)).toEqual([1, 2, 3]);
      expect(conversaDe(store).messages[1]).toMatchObject(muda);
      expect(conversaDe(store)).toMatchObject({
        timestamp: 1030,
        unread_count: 3,
      });
      expect(emitter.emit).not.toHaveBeenCalled();
    });

    it('a mensagem nova entra no fim, com o horário e o contador dela', () => {
      const store = montar({ mensagens: [mensagem(5)], aberta: true });
      store.dispatch(
        'addMessage',
        mensagem(6, { message_type: 0, conversation: { unread_count: 4 } })
      );

      expect(idsDe(store)).toEqual([5, 6]);
      expect(conversaDe(store)).toMatchObject({
        timestamp: 1060,
        unread_count: 4,
      });
      expect(emitter.emit).toHaveBeenCalledWith('SCROLL_TO_MESSAGE');
    });

    it('a enviada pelo painel entra provisória e vira a definitiva no mesmo lugar', async () => {
      const store = montar({ mensagens: [mensagem(5)], aberta: true });
      const provisoria = mensagem('uuid-1', {
        echo_id: 'uuid-1',
        created_at: 1060,
      });
      let responder;
      MessageApi.create.mockReturnValue(
        new Promise(resolve => {
          responder = resolve;
        })
      );
      const envio = store.dispatch('sendMessageWithData', provisoria);
      expect(idsDe(store)).toEqual([5, 'uuid-1']);

      store.dispatch('addMessage', mensagem(6, { echo_id: 'uuid-1' }));
      store.dispatch('updateMessage', mensagem(6, { status: 'delivered' }));
      responder({ data: mensagem(6) });
      await envio;

      expect(idsDe(store)).toEqual([5, 6]);
    });

    it.each([
      ['fechada', false],
      ['aberta', true],
    ])(
      'o aviso de atualização que chega antes do de criação não perde a mensagem nova: conversa %s',
      (_, aberta) => {
        const store = montar({ mensagens: [mensagem(5)], aberta });
        const nova = { conversation: { unread_count: 4 } };
        store.dispatch('updateMessage', mensagem(6, nova));

        expect(idsDe(store)).toEqual([5, 6]);
        expect(conversaDe(store)).toMatchObject({
          timestamp: 1060,
          unread_count: 4,
        });

        store.dispatch('addMessage', mensagem(6, nova));
        expect(idsDe(store)).toEqual([5, 6]);
      }
    );

    it('a nova do mesmo segundo da última também entra no fim', () => {
      const store = montar({ mensagens: [mensagem(5)] });
      store.dispatch('updateMessage', mensagem(6, { created_at: 1050 }));

      expect(idsDe(store)).toEqual([5, 6]);
    });

    it('a primeira mensagem de uma conversa vazia entra pelo aviso de atualização', () => {
      const store = montar({ mensagens: [] });
      store.dispatch('updateMessage', mensagem(1));

      expect(idsDe(store)).toEqual([1]);
    });

    it('a atualização de conversa que não está na lista não faz nada', () => {
      const store = montar({ mensagens: [mensagem(5)] });
      store.dispatch('updateMessage', mensagem(6, { conversation_id: 99 }));

      expect(idsDe(store)).toEqual([5]);
    });

    it('a mensagem provisória com o relógio adiantado não esconde a nova', () => {
      const store = montar({
        mensagens: [mensagem(5), mensagem('uuid-1', { created_at: 9999 })],
        aberta: true,
      });
      store.dispatch('updateMessage', mensagem(6));

      expect(idsDe(store)).toEqual([5, 'uuid-1', 6]);
    });
  });

  describe('a atualização de uma mensagem antiga que não está na memória', () => {
    it('com a conversa fechada, não vira a última nem mexe no horário e no contador', () => {
      const store = montar({ mensagens: [mensagem(5)] });
      store.dispatch('updateMessage', mensagem(3, { status: 'read' }));

      expect(idsDe(store)).toEqual([5]);
      expect(getLastMessage(conversaDe(store)).id).toBe(5);
      expect(conversaDe(store)).toMatchObject({
        timestamp: 1050,
        unread_count: 3,
      });
    });

    it('do mesmo segundo da última, também não vira a última', () => {
      const store = montar({ mensagens: [mensagem(5)] });
      store.dispatch('updateMessage', mensagem(4, { created_at: 1050 }));

      expect(idsDe(store)).toEqual([5]);
    });

    it('com a conversa aberta, não entra no fim nem rola a tela', () => {
      const store = montar({
        mensagens: [mensagem(4), mensagem(5)],
        aberta: true,
      });
      store.dispatch('updateMessage', mensagem(2, { status: 'read' }));

      expect(idsDe(store)).toEqual([4, 5]);
      expect(conversaDe(store)).toMatchObject({
        timestamp: 1050,
        unread_count: 3,
      });
      expect(emitter.emit).not.toHaveBeenCalled();
    });

    it('ao abrir a conversa depois, a ordem é a da API', async () => {
      const store = montar({ mensagens: [mensagem(5)] });
      store.dispatch('updateMessage', mensagem(3, { status: 'read' }));
      MessageApi.getPreviousMessages.mockResolvedValue({
        data: {
          meta: {},
          payload: [
            mensagem(1),
            mensagem(2),
            mensagem(3, { status: 'read' }),
            mensagem(4),
          ],
        },
      });
      await store.dispatch('setActiveChat', { data: conversaDe(store) });

      expect(MessageApi.getPreviousMessages).toHaveBeenCalledWith(
        expect.objectContaining({ before: 5 })
      );
      expect(idsDe(store)).toEqual([1, 2, 3, 4, 5]);
    });

    it('a que falta no meio das carregadas entra no lugar dela, porque abrir não a buscaria', () => {
      const store = montar({
        mensagens: [mensagem(3), mensagem(5)],
        aberta: true,
      });
      store.dispatch('updateMessage', mensagem(4));

      expect(idsDe(store)).toEqual([3, 4, 5]);
      expect(conversaDe(store)).toMatchObject({
        timestamp: 1050,
        unread_count: 3,
      });
      expect(emitter.emit).not.toHaveBeenCalled();
    });

    it('com a conversa toda carregada, a gravada depois com data anterior entra na frente, porque nada mais a buscaria', () => {
      const store = montar({
        mensagens: [mensagem(5), mensagem(6)],
        aberta: true,
        allMessagesLoaded: true,
      });
      store.dispatch('updateMessage', mensagem(7, { created_at: 1001 }));

      expect(idsDe(store)).toEqual([7, 5, 6]);
      expect(getLastMessage(conversaDe(store)).id).toBe(6);
      expect(conversaDe(store)).toMatchObject({
        timestamp: 1060,
        unread_count: 3,
      });
      expect(emitter.emit).not.toHaveBeenCalled();
    });

    it('na volta da conexão, a gravada com data antiga fica para a rolagem, que não pula as do meio (#3352)', async () => {
      const store = montar({
        mensagens: [mensagem(50), mensagem(51)],
        aberta: true,
        dataFetched: true,
      });
      store.commit('SET_LAST_MESSAGE_ID_FOR_SYNC_CONVERSATION', {
        conversationId: CONVERSA,
        messageId: 51,
      });
      const campanha = mensagem(52, { created_at: 1200 });
      const noMeio = mensagem(54, { created_at: 1505 });
      MessageApi.getPreviousMessages.mockResolvedValue({
        data: { meta: {}, payload: [campanha, noMeio, mensagem(53)] },
      });
      await store.dispatch('syncActiveConversationMessages', {
        conversationId: CONVERSA,
      });
      expect(idsDe(store)).toEqual([50, 54, 51, 53]);

      MessageApi.getPreviousMessages.mockResolvedValue({
        data: { meta: {}, payload: [campanha, mensagem(49)] },
      });
      await store.dispatch('fetchPreviousMessages', {
        conversationId: CONVERSA,
        before: 50,
      });
      expect(idsDe(store)).toEqual([52, 49, 50, 54, 51, 53]);
    });

    it('na volta da conexão, a conversa aberta durante a queda recebe as últimas, porque a busca dela falhou (#3352)', async () => {
      const store = montar({ mensagens: [mensagem(51)], aberta: true });
      MessageApi.getPreviousMessages.mockResolvedValue({
        data: { meta: {}, payload: [mensagem(49), mensagem(50), mensagem(51)] },
      });
      await store.dispatch('syncActiveConversationMessages', {
        conversationId: CONVERSA,
      });

      expect(idsDe(store)).toEqual([49, 50, 51]);
    });

    it('na volta da conexão, com a busca falha e a marca da última gravada, a com data antiga fica para quando a conversa for reaberta (#3352)', async () => {
      const store = montar({ mensagens: [mensagem(51)], aberta: true });
      store.commit('SET_LAST_MESSAGE_ID_FOR_SYNC_CONVERSATION', {
        conversationId: CONVERSA,
        messageId: 51,
      });
      MessageApi.getPreviousMessages.mockResolvedValue({
        data: {
          meta: {},
          payload: [mensagem(52, { created_at: 1200 }), mensagem(53)],
        },
      });
      await store.dispatch('syncActiveConversationMessages', {
        conversationId: CONVERSA,
      });

      expect(MessageApi.getPreviousMessages).toHaveBeenCalledWith(
        expect.objectContaining({ after: 51 })
      );
      expect(idsDe(store)).toEqual([51, 53]);
    });

    it('na volta da conexão, com a conversa toda carregada, a gravada com data antiga entra no lugar dela (#3352)', async () => {
      const store = montar({
        mensagens: [mensagem(50), mensagem(51)],
        aberta: true,
        dataFetched: true,
        allMessagesLoaded: true,
      });
      store.commit('SET_LAST_MESSAGE_ID_FOR_SYNC_CONVERSATION', {
        conversationId: CONVERSA,
        messageId: 51,
      });
      MessageApi.getPreviousMessages.mockResolvedValue({
        data: { meta: {}, payload: [mensagem(52, { created_at: 1200 })] },
      });
      await store.dispatch('syncActiveConversationMessages', {
        conversationId: CONVERSA,
      });

      expect(idsDe(store)).toEqual([52, 50, 51]);
    });

    it('a prévia da lista mostra a edição quando depois dela só houve aviso do sistema', () => {
      const store = montar({
        mensagens: [mensagem(5, { message_type: 2 })],
        last_non_activity_message: mensagem(4),
      });
      store.dispatch('updateMessage', mensagem(4, { content: 'corrigido' }));

      expect(idsDe(store)).toEqual([5]);
      expect(getLastMessage(conversaDe(store)).content).toBe('corrigido');
      expect(conversaDe(store).timestamp).toBe(1050);
    });
  });
});
