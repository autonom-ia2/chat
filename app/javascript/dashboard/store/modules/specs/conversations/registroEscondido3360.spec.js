import { createStore } from 'vuex';
import conversations from '../../conversations';
import { getLastMessage } from 'dashboard/helper/conversationHelper';
import { emitter } from 'shared/helpers/mitt';

vi.mock('shared/helpers/mitt', () => ({
  emitter: { emit: vi.fn(), on: vi.fn(), off: vi.fn() },
}));

const CONVERSA = 7;
const RECEBIDA = 0;
const ENVIADA = 1;
const AVISO = 2;

const mensagem = (id, extra = {}) => ({
  id,
  conversation_id: CONVERSA,
  content: `mensagem ${id}`,
  message_type: RECEBIDA,
  content_type: 'text',
  status: 'sent',
  created_at: 1000 + id * 10,
  content_attributes: {},
  conversation: { unread_count: 5 },
  ...extra,
});

// A reação, a edição, o desfecho de ligação e o voto retirado chegam assim, além da atualização da mensagem em que mexem.
const escondida = (id, extra = {}) =>
  mensagem(id, {
    message_type: AVISO,
    content_attributes: { c2y_hidden: true },
    ...extra,
  });

const montar = (mensagens, conversa = {}) =>
  createStore({
    modules: {
      conversations: {
        ...conversations,
        state: {
          ...conversations.state,
          allConversations: [
            {
              id: CONVERSA,
              messages: mensagens,
              timestamp: 1010,
              unread_count: 2,
              meta: {},
              ...conversa,
            },
          ],
          selectedChatId: null,
          attachments: {},
        },
        actions: {
          ...conversations.actions,
          autoTranslateMessages: () => {},
        },
      },
    },
    getters: { getCurrentUserID: () => 1 },
  });

const conversaDe = store => store.state.conversations.allConversations[0];
const idsDe = store => conversaDe(store).messages.map(({ id }) => id);

describe('registro escondido na lista de conversas (#3360)', () => {
  it.each(['addMessage', 'updateMessage'])(
    'entra na memória sem trocar horário, contador e prévia (%s)',
    aviso => {
      const store = montar([mensagem(1)]);
      store.dispatch(aviso, escondida(2));

      expect(idsDe(store)).toEqual([1, 2]);
      expect(conversaDe(store)).toMatchObject({
        timestamp: 1010,
        unread_count: 2,
      });
      expect(getLastMessage(conversaDe(store)).id).toBe(1);
    }
  );

  it('não vira a prévia da conversa que só tem avisos do sistema', () => {
    const store = montar([mensagem(1, { message_type: AVISO })]);
    store.dispatch('addMessage', escondida(2));

    expect(getLastMessage(conversaDe(store)).id).toBe(1);
  });

  it('a reação aparece na hora na mensagem reagida', () => {
    const store = montar([mensagem(1)]);
    const reactions = [{ emoji: '👍' }];
    store.dispatch('updateMessage', {
      ...mensagem(1),
      content_attributes: { reactions },
    });
    store.dispatch('addMessage', escondida(2));

    expect(conversaDe(store).messages[0].content_attributes.reactions).toEqual(
      reactions
    );
    expect(conversaDe(store).timestamp).toBe(1010);
  });

  it.each([
    ['recebida', { message_type: RECEBIDA }],
    ['enviada', { message_type: ENVIADA }],
    ['nota privada', { message_type: ENVIADA, private: true }],
    ['aviso do sistema', { message_type: AVISO }],
    // O voto e a resposta a convite são mensagem do cliente: o servidor também sobe a conversa.
    ['voto na enquete', { content_attributes: { c2y_hidden: true } }],
  ])('continua trocando horário e contador: %s', (_, extra) => {
    const store = montar([mensagem(1)]);
    store.dispatch('addMessage', mensagem(2, extra));

    expect(idsDe(store)).toEqual([1, 2]);
    expect(conversaDe(store)).toMatchObject({
      timestamp: 1020,
      unread_count: 5,
    });
  });

  it('a mensagem comum que chega depois da escondida troca o horário e a prévia', () => {
    const store = montar([mensagem(1)]);
    store.dispatch('addMessage', escondida(2));
    store.dispatch('addMessage', mensagem(3));

    expect(conversaDe(store)).toMatchObject({
      timestamp: 1030,
      unread_count: 5,
    });
    expect(getLastMessage(conversaDe(store)).id).toBe(3);
  });

  // O aviso à tela rola a conversa aberta e a marca como lida (MessagesView, onScrollToMessage).
  describe('com a conversa aberta (#3362)', () => {
    const aberta = mensagens => {
      const store = montar(mensagens);
      store.state.conversations.selectedChatId = CONVERSA;
      emitter.emit.mockClear();
      return store;
    };

    it.each(['addMessage', 'updateMessage'])(
      'a escondida não avisa a tela (%s)',
      aviso => {
        const store = aberta([mensagem(1)]);
        store.dispatch(aviso, escondida(2));

        expect(idsDe(store)).toEqual([1, 2]);
        expect(emitter.emit).not.toHaveBeenCalled();
      }
    );

    it.each([
      ['recebida', { message_type: RECEBIDA }],
      ['enviada', { message_type: ENVIADA }],
      ['nota privada', { message_type: ENVIADA, private: true }],
      ['aviso do sistema', { message_type: AVISO }],
      ['voto na enquete', { content_attributes: { c2y_hidden: true } }],
    ])('continua avisando a tela: %s', (_, extra) => {
      const store = aberta([mensagem(1)]);
      store.dispatch('addMessage', mensagem(2, extra));

      expect(emitter.emit).toHaveBeenCalledExactlyOnceWith('SCROLL_TO_MESSAGE');
    });
  });
});
