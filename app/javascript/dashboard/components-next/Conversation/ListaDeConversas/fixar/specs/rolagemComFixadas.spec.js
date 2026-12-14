import { flushPromises, shallowMount } from '@vue/test-utils';
import { createRouter, createMemoryHistory } from 'vue-router';
import { createI18n } from 'vue-i18n';
import { emitter } from 'shared/helpers/mitt';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import store from 'dashboard/store';
import ChatList from 'dashboard/components/ChatList.vue';
import ConversationApi from 'dashboard/api/inbox/conversation';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';

// #3363 — a lista e a loja de verdade contra um servidor de mentira que ordena e pagina como o de verdade: fixadas
// primeiro, depois a última atividade, 25 por página. Cada cena rola até o fim e confere que nada se repete nem falta.
const POR_PAGINA = 25;
const TOTAL = 80;
const EU = 5;
const AGORA = 1_800_000_000;

const servidor = { conversas: [], fixadas: [], pedidos: [] };
const conversa = (id, extras = {}) => ({
  id,
  status: 'open',
  inbox_id: 1,
  labels: [],
  messages: [],
  // A conversa 1 é a mais nova.
  last_activity_at: AGORA - id * 60,
  timestamp: AGORA - id * 60,
  created_at: AGORA - id * 60,
  updated_at: AGORA,
  meta: { sender: { id }, assignee: { id: EU }, assignee_type: 'User' },
  ...extras,
});
const ordemDoServidor = () =>
  [...servidor.conversas].sort(
    (a, b) =>
      servidor.fixadas.includes(b.id) - servidor.fixadas.includes(a.id) ||
      b.last_activity_at - a.last_activity_at
  );
const pagina = numero => ({
  payload: ordemDoServidor()
    .slice((numero - 1) * POR_PAGINA, numero * POR_PAGINA)
    .map(item => structuredClone(item)),
  meta: { mine_count: TOTAL, unassigned_count: 0, all_count: TOTAL },
});

const axiosFalso = {
  get: vi.fn(async (url, { params } = {}) => {
    if (url.endsWith('/conversas_fixadas')) {
      return { data: { payload: [...servidor.fixadas] } };
    }
    if (url.endsWith('/conversations')) {
      servidor.pedidos.push(params);
      return { data: { data: pagina(params.page) } };
    }
    return { data: { payload: [], meta: {} } };
  }),
  post: vi.fn(async (url, corpo, { params } = {}) => {
    if (url.endsWith('/filter')) {
      servidor.pedidos.push(params);
      return { data: pagina(params.page) };
    }
    servidor.fixadas.push(Number(url.split('/').at(-2)));
    return { data: {} };
  }),
  delete: vi.fn(async url => {
    const id = Number(url.split('/').at(-2));
    servidor.fixadas = servidor.fixadas.filter(fixada => fixada !== id);
    return { data: {} };
  }),
};

// A rota na loja, como o vuex-router-sync faz no painel.
store.registerModule('route', {
  state: { name: 'home', params: { accountId: 1 }, query: {} },
});

describe('rolagem da lista com fixadas (#3363)', () => {
  let wrapper;
  let axiosAntes;
  let pararDeOrdenar;
  const lista = () => wrapper.findComponent({ name: 'ConversationList' });
  const naTela = () =>
    lista()
      .props('conversationList')
      .map(({ id }) => id);
  const rolar = async () => {
    lista().vm.$emit('loadMore');
    await flushPromises();
  };
  const rolarAteOFim = async () => {
    for (let vez = 0; vez < 12; vez += 1) {
      // eslint-disable-next-line no-await-in-loop
      await rolar();
    }
  };
  const tudoNaOrdem = () => ordemDoServidor().map(({ id }) => id);
  const trocar = async id => {
    const acao = servidor.fixadas.includes(id) ? 'desafixar' : 'fixar';
    await store.dispatch(`conversasFixadas/${acao}`, id);
    await flushPromises();
  };
  const emOutraTela = async fixadas => {
    servidor.fixadas = fixadas;
    await store.dispatch('conversasFixadas/ler');
    await flushPromises();
  };

  const montar = async (fixadas = []) => {
    Object.assign(servidor, {
      conversas: Array.from({ length: TOTAL }, (_, i) => conversa(i + 1)),
      fixadas,
      pedidos: [],
    });
    store.commit('conversasFixadas/SET_CONVERSAS_FIXADAS', null);
    const router = createRouter({
      history: createMemoryHistory(),
      routes: [
        {
          path: '/app/accounts/:accountId/dashboard',
          name: 'home',
          component: { render: () => null },
        },
      ],
    });
    await router.push('/app/accounts/1/dashboard');
    wrapper = shallowMount(ChatList, {
      global: {
        plugins: [
          router,
          store,
          createI18n({ legacy: false, locale: 'en', missingWarn: false }),
        ],
      },
    });
    await flushPromises();
  };

  beforeEach(() => {
    // No painel, quem mantém a loja em ordem é a tela em volta da lista (ConversationView).
    pararDeOrdenar = store.watch(
      (_, getters) => getters.getAllConversations.length,
      () => {}
    );
    axiosAntes = window.axios;
    window.axios = axiosFalso;
    store.commit('SET_CURRENT_USER', {
      id: EU,
      account_id: 1,
      accounts: [{ id: 1, role: 'administrator', permissions: [] }],
      ui_settings: {},
    });
    store.commit('accounts/ADD_ACCOUNT', {
      id: 1,
      features: { [FEATURE_FLAGS.LISTA_QUEM_ESPERA]: true },
    });
  });
  afterEach(() => {
    wrapper.unmount();
    pararDeOrdenar();
    window.axios = axiosAntes;
  });

  it('sem nada fixado, a lista, a ordem e os pedidos são os de sempre', async () => {
    await montar();
    expect(naTela()).toEqual(tudoNaOrdem().slice(0, POR_PAGINA));
    expect(servidor.pedidos.map(({ page }) => page)).toEqual([1]);

    await rolarAteOFim();

    expect(naTela()).toEqual(tudoNaOrdem());
    expect(servidor.pedidos.map(({ page }) => page)).toEqual([1, 2, 3, 4, 5]);
  });

  it('a fixada antiga, que estaria na última página, abre no topo', async () => {
    await montar([78]);
    expect(naTela().slice(0, 3)).toEqual([78, 1, 2]);

    await rolarAteOFim();
    expect(naTela()).toEqual(tudoNaOrdem());
  });

  it('mensagem nova numa comum não passa à frente das fixadas', async () => {
    await montar([78]);
    store.dispatch('updateConversationLastActivity', {
      conversationId: 20,
      lastActivityAt: AGORA + 60,
    });
    await flushPromises();
    expect(naTela().slice(0, 2)).toEqual([78, 20]);
  });

  it('fixar no meio da rolagem: vai ao topo, sem pedir a lista de novo, e o resto vem sem repetir nem faltar', async () => {
    await montar();
    await rolar();
    const pedidosAntes = servidor.pedidos.length;

    await trocar(40);

    expect(naTela()[0]).toBe(40);
    expect(servidor.pedidos).toHaveLength(pedidosAntes);
    await rolarAteOFim();
    expect(naTela()).toEqual(tudoNaOrdem());
  });

  it('desafixar antigas no meio da rolagem não pula conversa', async () => {
    await montar([78, 79, 80]);
    await rolar();
    expect(naTela()).toEqual(tudoNaOrdem().slice(0, 2 * POR_PAGINA));

    await trocar(78);
    await trocar(80);
    await rolarAteOFim();

    expect(naTela()).toEqual(tudoNaOrdem());
    expect(naTela()[0]).toBe(79);
  });

  it('desafixar com uma página a caminho não pula conversa', async () => {
    await montar([80]);
    let soltar;
    const espera = new Promise(resolve => {
      soltar = resolve;
    });
    const daOrdemAntiga = { data: { data: pagina(2) } };
    axiosFalso.get.mockImplementationOnce(async () => {
      await espera;
      return daOrdemAntiga;
    });
    lista().vm.$emit('loadMore');
    await trocar(80);
    soltar();
    await flushPromises();

    await rolarAteOFim();
    expect(naTela()).toEqual(tudoNaOrdem());
  });

  it('fixar em outra tela traz ao topo a que esta lista ainda não tinha; desafixar lá devolve ao lugar', async () => {
    await montar();
    expect(naTela()).not.toContain(78);

    await emOutraTela([78]);
    expect(naTela()[0]).toBe(78);

    await emOutraTela([]);
    await rolarAteOFim();
    expect(naTela()).toEqual(tudoNaOrdem());
  });

  it('ao voltar a conexão, relê o que está fixado', async () => {
    await montar();
    servidor.fixadas = [78];
    emitter.emit(BUS_EVENTS.WEBSOCKET_RECONNECT_COMPLETED);
    await flushPromises();
    expect(naTela()[0]).toBe(78);
  });

  it('com a ordenação por não lidas, a fixada também fica na frente', async () => {
    await montar([30]);
    servidor.conversas[9].unread_count = 4;
    store.commit('UPDATE_MESSAGE_UNREAD_COUNT', { id: 10, unreadCount: 4 });
    wrapper
      .findComponent({ name: 'ListaCabecalho' })
      .vm.$emit('basicFilterChange', 'unread', 'sort');
    await flushPromises();
    expect(naTela().slice(0, 2)).toEqual([30, 10]);
  });

  it('recomeçar as páginas não fecha o painel de filtros que a pessoa está editando', async () => {
    const filtros = [
      {
        attribute_key: 'status',
        filter_operator: 'equal_to',
        values: [{ id: 'open', name: 'open' }],
        query_operator: 'and',
      },
    ];
    await montar([78]);
    await store.dispatch('setConversationFilters', filtros);
    await store.dispatch('applyConversationFilters', { filters: filtros });
    await flushPromises();
    wrapper.vm.showAdvancedFilters = true;

    await emOutraTela([]);

    expect(wrapper.vm.showAdvancedFilters).toBe(true);
    await store.dispatch('clearConversationFilters');
  });

  it('o histórico de um contato segue na ordem do tempo, sem fixadas na frente', async () => {
    const doContato = [
      { attribute_key: 'contact_id', filter_operator: 'equal_to', values: [9] },
    ];
    await montar([78]);
    servidor.conversas.forEach(({ meta }) => {
      meta.sender.id = 9;
    });
    await store.dispatch('emptyAllConversations');
    await store.dispatch('setConversationFilters', doContato);
    await store.dispatch('applyConversationFilters', { filters: doContato });
    await flushPromises();

    expect(naTela()).toContain(78);
    expect(naTela()[0]).toBe(1);
    await store.dispatch('clearConversationFilters');
  });

  it('com a lista nova desligada, nada fica preso no topo', async () => {
    store.commit('accounts/EDIT_ACCOUNT', { id: 1, features: {} });
    await montar([78]);
    expect(naTela()[0]).toBe(1);
  });

  it('a lista e o filtro avançado pedem as fixadas na frente', async () => {
    await montar();
    expect(servidor.pedidos[0].fixadas_primeiro).toBe(1);
    await ConversationApi.filter({ queryData: {}, page: 1 });
    expect(servidor.pedidos.at(-1).fixadas_primeiro).toBe(1);
  });
});
