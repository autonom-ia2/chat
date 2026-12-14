import { shallowMount } from '@vue/test-utils';
import { createStore } from 'vuex';
import {
  ESPERA_DE_QUEM_PASSA,
  useAoFicar,
} from 'dashboard/composables/useAoFicar';
import conversas from 'dashboard/store/modules/conversations/actions';
import ConversationBox from '../ConversationBox.vue';
import MessagesView from '../MessagesView.vue';

// #3401: troca de conversa pela ação de verdade da store, que é quem avisa que a pessoa está passando.
const conversa = id => ({
  id,
  inbox_id: 100 + id,
  messages: [],
  dataFetched: true,
});
const pecas = {
  // Etiquetas da conversa e quem pode atender na caixa dela.
  ConversationBox: store =>
    shallowMount(ConversationBox, {
      global: { plugins: [store], stubs: { 'woot-tabs': true } },
    }),
  // Anexos, sugestões de etiqueta e, para quem só lê, quem participa: os métodos e o watch sobre um "this" de mentira.
  MessagesView: store => {
    const { methods, watch } = MessagesView;
    const tela = {
      $store: store,
      aoFicar: useAoFicar(),
      canOperate: false,
      resetReplyEditorHeight: vi.fn(),
      get currentChat() {
        return store.getters.getSelectedChat;
      },
    };
    [
      'buscarOQueAcompanha',
      'fetchAllAttachmentsFromCurrentChat',
      'fetchSuggestions',
      'fetchParticipantsForReading',
    ].forEach(nome => {
      tela[nome] = methods[nome].bind(tela);
    });
    store.watch(
      (_, getters) => getters.getSelectedChat,
      (nova, antiga) => watch.currentChat.call(tela, nova, antiga),
      { flush: 'sync' }
    );
    return { unmount() {} };
  },
};
const PEDIDOS = {
  ConversationBox: ['conversationLabels/get', 'inboxAssignableAgents/fetch'],
  MessagesView: ['fetchAllAttachments', 'conversationWatchers/show'],
};

describe.each(Object.keys(pecas))('#3401 %s ao passar rápido', peca => {
  let store;
  let tela;
  let pedidos;

  const trocar = async id => {
    vi.advanceTimersByTime(500);
    await store.dispatch('setActiveChat', { data: conversa(id) });
    await tela.vm?.$nextTick();
  };
  const conversasPedidas = nome =>
    pedidos.filter(pedido => pedido.nome === nome).map(({ id }) => id);

  beforeEach(() => {
    vi.useFakeTimers({ toFake: ['setTimeout', 'clearTimeout'] });
    pedidos = [];
    const anotar = nome => (_, dados) => {
      const id =
        dados?.conversationId ??
        (dados?.inboxIds ? dados.inboxIds[0] - 100 : dados);
      pedidos.push({ nome, id });
    };
    store = createStore({
      state: { atual: { id: null } },
      getters: {
        getSelectedChat: state => state.atual,
        'dashboardApps/getRecords': () => [],
      },
      mutations: {
        SET_CURRENT_CHAT_WINDOW(state, nova) {
          state.atual = nova;
        },
      },
      actions: {
        setActiveChat: conversas.setActiveChat,
        'dashboardApps/get': () => {},
        ...Object.fromEntries(PEDIDOS[peca].map(nome => [nome, anotar(nome)])),
      },
    });
    tela = pecas[peca](store);
  });

  afterEach(() => {
    tela.unmount();
    vi.runAllTimers();
    vi.useRealTimers();
  });

  it.each(PEDIDOS[peca])(
    '%s: só nas duas primeiras conversas e naquela em que a pessoa fica',
    async nome => {
      for (let id = 1; id <= 20; id += 1) {
        // eslint-disable-next-line no-await-in-loop
        await trocar(id);
      }
      expect(conversasPedidas(nome)).toEqual([1, 2]);

      vi.advanceTimersByTime(ESPERA_DE_QUEM_PASSA);
      expect(conversasPedidas(nome)).toEqual([1, 2, 20]);
    }
  );
});
