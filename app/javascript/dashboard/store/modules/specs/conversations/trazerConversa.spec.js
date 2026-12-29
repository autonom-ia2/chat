import { createStore } from 'vuex';
import { flushPromises } from '@vue/test-utils';
import ConversationApi from 'dashboard/api/inbox/conversation';
import conversations from '../../conversations';
import conversationPage from '../../conversationPage';
import {
  RELEITURA_AO_VIVO_MS,
  cancelarReleituraDoFiltroDoLink,
} from '../../conversations/actions';
import { ESPERA_DEPOIS_DA_RECUSA_MS } from '../../conversations/actions/trazerConversa';

vi.mock('dashboard/api/inbox/conversation');

// #4258: o cliente que já esperava resposta escreve de novo e a conversa está fora do trecho carregado. O servidor só
// manda `message.created` (o `waiting_since` não muda, então não há `conversation.updated`).
const EU = 5;
const DIA = 86400;
const AGORA = 1797260400;

const conversa = (id, extra = {}) => ({
  id,
  inbox_id: 1,
  status: 'open',
  labels: [],
  messages: [{ id: id * 100, message_type: 0, created_at: AGORA - id * DIA }],
  meta: { sender: { id }, assignee: { id: EU }, assignee_type: 'User' },
  waiting_since: AGORA - id * DIA,
  last_activity_at: AGORA - id * DIA,
  updated_at: AGORA - id * DIA,
  created_at: AGORA - 30 * DIA,
  unread_count: 1,
  ...extra,
});

const mensagem = (conversationId, extra = {}) => ({
  id: 9000,
  message_type: 0,
  private: false,
  content: 'Oi, ainda estou esperando',
  conversation_id: conversationId,
  inbox_id: 1,
  created_at: AGORA,
  conversation: {
    assignee_id: EU,
    last_activity_at: AGORA,
    last_message_at: AGORA,
    unread_count: 2,
  },
  ...extra,
});

const montarStore = ({
  rota = 'home',
  query = {},
  filtros = {},
  aplicados = [],
  paginas = { me: 1 },
} = {}) => {
  const user = {
    id: EU,
    accounts: [{ id: 1, role: 'agent', permissions: ['agent'] }],
  };
  const conversationFilters = {
    assigneeType: 'me',
    status: 'open',
    page: 1,
    ...filtros,
  };
  const refazerContagens = vi.fn();
  const gravarEtiquetas = vi.fn();
  const store = createStore({
    state: { route: { name: rota, query } },
    getters: {
      getCurrentUser: () => user,
      getCurrentUserID: () => EU,
      getCurrentAccountId: () => 1,
      'accounts/getAccount': () => () => ({}),
      'accounts/isFeatureEnabledonAccount': () => () => false,
      'integrations/getIntegration': () => () => ({}),
    },
    modules: {
      conversations: {
        ...conversations,
        state: () => ({
          ...conversations.state,
          allConversations: [conversa(1), conversa(2)],
          conversationFilters,
          appliedFilters: aplicados,
          chatSortFilter: 'last_activity_at_desc',
        }),
      },
      conversationPage: {
        ...conversationPage,
        state: () => ({
          currentPage: {
            me: 0,
            unassigned: 0,
            all: 0,
            appliedFilters: 0,
            ...paginas,
          },
          hasEndReached: {},
        }),
      },
      contacts: { namespaced: true, mutations: { SET_CONTACT_ITEM() {} } },
      conversationLabels: {
        namespaced: true,
        actions: { setConversationLabel: gravarEtiquetas },
      },
      conversationStats: {
        namespaced: true,
        actions: { get: refazerContagens },
      },
    },
  });
  // O que a lista da tela mostra, na ordem da tela.
  const naTela = (aba = 'getMineChats') => {
    // eslint-disable-next-line no-unused-expressions
    store.getters.getAllConversations;
    return store.getters[aba](store.getters.getChatListFilters).map(
      ({ id }) => id
    );
  };
  // Como o actionCable entrega o `message.created`.
  const chega = message => {
    store.dispatch('addMessage', message);
    store.dispatch('updateConversationLastActivity', {
      conversationId: message.conversation_id,
      lastActivityAt: message.conversation.last_activity_at,
    });
  };
  return { store, naTela, chega, refazerContagens, gravarEtiquetas };
};

const servidorTem = (id, extra = {}) =>
  ConversationApi.show.mockResolvedValue({
    data: conversa(id, {
      messages: [mensagem(id)],
      last_activity_at: AGORA,
      updated_at: AGORA,
      unread_count: 2,
      ...extra,
    }),
  });

const recusar = status =>
  ConversationApi.show.mockImplementation(async () => {
    throw Object.assign(new Error('recusada'), { response: { status } });
  });

// Cada teste usa uma conversa própria: a recusa fica lembrada entre um pedido e outro.
describe('mensagem de cliente em conversa fora da lista (#4258)', () => {
  beforeEach(() => {
    ConversationApi.show.mockReset();
  });
  afterEach(() => {
    cancelarReleituraDoFiltroDoLink();
    vi.useRealTimers();
  });

  it('quem já esperava escreve de novo e a conversa entra no topo da lista', async () => {
    servidorTem(6);
    const { chega, naTela, refazerContagens } = montarStore();
    expect(naTela()).toEqual([1, 2]);

    chega(mensagem(6));
    await flushPromises();

    expect(naTela()).toEqual([6, 1, 2]);
    // Ela já estava na contagem da aba.
    expect(refazerContagens).not.toHaveBeenCalled();
  });

  it('entra na posição da ordenação em uso', async () => {
    servidorTem(7);
    const { store, chega, naTela } = montarStore();
    store.dispatch('setChatSortFilter', 'waiting_since_desc');

    chega(mensagem(7));
    await flushPromises();

    expect(naTela()).toEqual([1, 2, 7]);
  });

  it('várias mensagens seguidas fazem uma leitura só, e nenhuma se perde', async () => {
    let responder;
    ConversationApi.show.mockReturnValue(
      new Promise(resolve => {
        responder = resolve;
      })
    );
    const { store, chega } = montarStore();
    const segunda = mensagem(8, { id: 9001, created_at: AGORA + 5 });
    segunda.conversation.last_activity_at = AGORA + 5;
    segunda.conversation.unread_count = 3;

    chega(mensagem(8));
    chega(segunda);
    // O servidor respondeu com a conversa de antes da segunda.
    responder({
      data: conversa(8, { messages: [mensagem(8)], last_activity_at: AGORA }),
    });
    await flushPromises();
    const naLista = store.getters.getConversationById(8);
    expect(naLista.messages.map(({ id }) => id)).toEqual([9000, 9001]);
    expect(naLista.unread_count).toBe(3);
    expect(naLista.last_activity_at).toBe(AGORA + 5);

    chega(mensagem(8, { id: 9002 }));
    await flushPromises();
    expect(ConversationApi.show).toHaveBeenCalledTimes(1);
  });

  it('a conversa que um evento trouxe durante a leitura não volta para a versão antiga', async () => {
    let responder;
    ConversationApi.show.mockReturnValue(
      new Promise(resolve => {
        responder = resolve;
      })
    );
    const { store, chega, gravarEtiquetas } = montarStore();
    chega(mensagem(9));
    store.commit(
      'UPDATE_CONVERSATION',
      conversa(9, { status: 'resolved', messages: [mensagem(9)] })
    );
    responder({ data: conversa(9, { messages: [mensagem(9)] }) });
    await flushPromises();

    expect(store.getters.getConversationById(9).status).toBe('resolved');
    expect(gravarEtiquetas).not.toHaveBeenCalled();
  });

  it('resposta em envio na conversa que um evento trouxe não faz perder a mensagem da espera', async () => {
    let responder;
    ConversationApi.show.mockReturnValue(
      new Promise(resolve => {
        responder = resolve;
      })
    );
    const { store, chega } = montarStore();
    chega(mensagem(21));
    chega(mensagem(21, { id: 9001 }));
    store.commit(
      'UPDATE_CONVERSATION',
      conversa(21, { messages: [mensagem(21), { id: 'uuid-1' }] })
    );
    responder({ data: conversa(21) });
    await flushPromises();

    expect(
      store.getters.getConversationById(21).messages.map(({ id }) => id)
    ).toEqual([9000, 'uuid-1', 9001]);
  });

  it('a resposta de um colega durante a leitura fica como a última mensagem', async () => {
    let responder;
    ConversationApi.show.mockReturnValue(
      new Promise(resolve => {
        responder = resolve;
      })
    );
    const { store, chega } = montarStore();
    const resposta = mensagem(23, { id: 9001, message_type: 1 });
    resposta.conversation.unread_count = 0;
    chega(mensagem(23));
    chega(resposta);
    responder({ data: conversa(23, { messages: [mensagem(23)] }) });
    await flushPromises();

    const naLista = store.getters.getConversationById(23);
    expect(naLista.messages.map(({ id }) => id)).toEqual([9000, 9001]);
    expect(naLista.unread_count).toBe(0);
  });

  it('quem perde o acesso durante a leitura não recebe a conversa', async () => {
    let responder;
    ConversationApi.show.mockReturnValue(
      new Promise(resolve => {
        responder = resolve;
      })
    );
    const { store, chega, naTela } = montarStore();
    chega(mensagem(22));
    store.dispatch('removeConversationLocally', 22);
    responder({ data: conversa(22) });
    await flushPromises();

    expect(naTela()).toEqual([1, 2]);
  });

  it('a conversa que não combina com o status ou a etiqueta não aparece', async () => {
    servidorTem(10, { status: 'pending' });
    const abertas = montarStore();
    abertas.chega(mensagem(10));
    await flushPromises();
    expect(abertas.naTela()).toEqual([1, 2]);

    servidorTem(10, { labels: ['outra'] });
    const daEtiqueta = montarStore({
      rota: 'label_conversations',
      filtros: { labels: ['vip'] },
    });
    daEtiqueta.chega(mensagem(10));
    await flushPromises();
    expect(daEtiqueta.naTela()).toEqual([]);
  });

  it('não lê conversa que não cabe na tela', async () => {
    const naoLe = async (opcoes, message) => {
      const { chega } = montarStore(opcoes);
      chega(message);
      await flushPromises();
      expect(ConversationApi.show).not.toHaveBeenCalled();
    };
    const deOutro = mensagem(11);
    deOutro.conversation.assignee_id = 77;

    await naoLe({}, mensagem(1));
    await naoLe({}, mensagem(11, { private: true }));
    await naoLe({}, mensagem(11, { message_type: 1 }));
    await naoLe({}, mensagem(11, { message_type: 2 }));
    await naoLe({}, deOutro);
    await naoLe({ filtros: { inboxId: '2' } }, mensagem(11));
    await naoLe({ filtros: { pasta: 'spam' } }, mensagem(11));
    await naoLe({ rota: 'conversation_mentions' }, mensagem(11));
    await naoLe({ rota: 'conversation_participating' }, mensagem(11));
    await naoLe({ rota: 'contacts_dashboard_index' }, mensagem(11));
  });

  it('a conversa de outra pessoa entra quando a aba Todas já foi aberta', async () => {
    const deOutro = mensagem(12);
    deOutro.conversation.assignee_id = 77;
    servidorTem(12, {
      meta: { sender: { id: 12 }, assignee: { id: 77 }, assignee_type: 'User' },
    });
    const { chega, naTela } = montarStore({ paginas: { me: 1, all: 1 } });

    chega(deOutro);
    await flushPromises();

    expect(naTela('getMineChats')).toEqual([1, 2]);
    expect(naTela('getAllStatusChats')).toEqual([12, 1, 2]);
  });

  it('com filtro avançado, entra só a que combina', async () => {
    const filtro = {
      attribute_key: 'priority',
      filter_operator: 'equal_to',
      values: ['urgent'],
      query_operator: 'and',
    };
    const { store, chega } = montarStore({ aplicados: [filtro] });
    const naTela = () =>
      store.getters.getFilteredConversations.map(({ id }) => id);

    servidorTem(13, { priority: 'low' });
    chega(mensagem(13));
    await flushPromises();
    expect(naTela()).toEqual([]);

    servidorTem(14, { priority: 'urgent' });
    chega(mensagem(14));
    await flushPromises();
    expect(naTela()).toEqual([14]);
  });

  it('sem acesso à conversa, não pede de novo a cada mensagem', async () => {
    vi.useFakeTimers();
    recusar(401);
    const { chega, naTela } = montarStore();

    chega(mensagem(15));
    await vi.advanceTimersByTimeAsync(0);
    chega(mensagem(15, { id: 9001 }));
    await vi.advanceTimersByTimeAsync(0);
    expect(ConversationApi.show).toHaveBeenCalledTimes(1);
    expect(naTela()).toEqual([1, 2]);

    await vi.advanceTimersByTimeAsync(ESPERA_DEPOIS_DA_RECUSA_MS);
    chega(mensagem(15, { id: 9002 }));
    expect(ConversationApi.show).toHaveBeenCalledTimes(2);
  });

  it('falha de rede não impede a próxima mensagem de trazer a conversa', async () => {
    ConversationApi.show.mockRejectedValueOnce(new Error('Network Error'));
    const { chega, naTela } = montarStore();
    chega(mensagem(16));
    await flushPromises();
    expect(naTela()).toEqual([1, 2]);

    servidorTem(16);
    chega(mensagem(16, { id: 9001 }));
    await flushPromises();
    expect(naTela()).toEqual([16, 1, 2]);
  });

  it.each([
    [{ esperando_min: '30' }, { esperandoMin: 30 }, 1, 1],
    [{ desde_dias: '30' }, { desdeDias: 30 }, 5, 1],
    // A releitura levaria ao topo quem já desceu mais de 5 páginas.
    [{ desde_dias: '30' }, { desdeDias: 30 }, 6, 0],
  ])(
    'filtro do link %o %o com %i página(s): %i releitura(s)',
    async (query, filtros, me, vezes) => {
      vi.useFakeTimers();
      const { store, chega } = montarStore({
        query,
        filtros,
        paginas: { me },
      });
      const reler = vi.fn();
      store.subscribeAction(({ type }) => {
        if (type === 'releerFiltroDoLink') reler();
      });

      chega(mensagem(17));
      await vi.advanceTimersByTimeAsync(RELEITURA_AO_VIVO_MS);

      expect(ConversationApi.show).not.toHaveBeenCalled();
      expect(reler).toHaveBeenCalledTimes(vezes);
    }
  );

  // #3901: a conversa de fora do período volta quando alguém escreve nele, e a contagem das abas muda.
  describe('com o filtro "Última mensagem"', () => {
    const dia = new Date(AGORA * 1000).toISOString().slice(0, 10);
    const filtros = {
      ultimaMensagemDe: dia,
      ultimaMensagemAte: dia,
      fuso: 'UTC',
    };

    it('mensagem do cliente ou do atendente no período traz a conversa e as contagens', async () => {
      servidorTem(18);
      const { chega, naTela, refazerContagens } = montarStore({ filtros });
      chega(mensagem(18, { message_type: 1 }));
      await flushPromises();

      expect(naTela()).toEqual([18]);
      expect(refazerContagens).toHaveBeenCalledTimes(1);
    });

    it('a de outra pessoa refaz as contagens, mesmo sem a aba Todas aberta', async () => {
      const deOutro = mensagem(20);
      deOutro.conversation.assignee_id = 77;
      servidorTem(20);
      const { chega, refazerContagens } = montarStore({ filtros });
      chega(deOutro);
      await flushPromises();
      expect(refazerContagens).toHaveBeenCalledTimes(1);
    });

    it('nota interna e mensagem de fora do período não trazem', async () => {
      const { chega } = montarStore({ filtros });
      chega(mensagem(19, { private: true }));
      chega(mensagem(19, { created_at: AGORA - 3 * DIA }));
      await flushPromises();
      expect(ConversationApi.show).not.toHaveBeenCalled();
    });
  });
});
