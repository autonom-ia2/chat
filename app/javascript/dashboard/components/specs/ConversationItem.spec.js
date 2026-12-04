import { defineComponent, h, ref } from 'vue';
import { flushPromises, shallowMount } from '@vue/test-utils';
import { createStore } from 'vuex';
import { createRouter, createMemoryHistory } from 'vue-router';
import CardDaConversa from 'dashboard/components-next/Conversation/ListaDeConversas/CardDaConversa.vue';
import ConversationItem from '../ConversationItem.vue';
import { CHAVE_DAS_FIXADAS } from 'dashboard/components-next/Conversation/ListaDeConversas/fixar/useFixadasNaLista';

// #1883: Ctrl/Cmd+clique numa conversa da lista filtrada pelo link abre a outra aba com o mesmo filtro.
const Vazio = { render: () => null };
const CartaoStub = defineComponent({
  name: 'ConversationCard',
  emits: ['click'],
  setup(_, { emit }) {
    return () => h('button', { onClick: evento => emit('click', evento) });
  },
});

// O card novo sem o miolo: as mesmas props e eventos, e o foco que volta aos pontinhos.
const focarOpcoes = vi.fn();
const CardStub = {
  name: 'CardDaConversa',
  props: CardDaConversa.props,
  emits: CardDaConversa.emits,
  methods: { focarOpcoes },
  template: '<div />',
};

const montar = async (
  inicio,
  {
    listaNova = false,
    showExpanded = false,
    podeOperar = true,
    fixadasNaLista,
  } = {}
) => {
  const router = createRouter({
    history: createMemoryHistory(),
    routes: [
      { path: '/app/accounts/:accountId/dashboard', name: 'home' },
      {
        path: '/app/accounts/:accountId/conversations/:conversation_id',
        name: 'inbox_conversation',
      },
      { path: '/app/accounts/:accountId/crm', name: 'crm_kanban_index' },
    ].map(rota => ({ ...rota, component: Vazio })),
  });
  await router.push(inicio);
  await router.isReady();
  const store = createStore({
    getters: {
      getSelectedChat: () => ({ id: 99 }),
      'inboxes/getInboxes': () => [],
      'inboxes/getInbox': () => () => ({ id: 1 }),
      getSelectedInbox: () => null,
      getCurrentAccountId: () => 1,
      'contacts/getContact': () => () => ({}),
      canOperateConversation: () => () => podeOperar,
      'accounts/isFeatureEnabledonAccount': () => (_conta, chave) =>
        listaNova && chave === 'lista_quem_espera',
    },
  });
  const provides = Object.fromEntries(
    [
      'selectConversation',
      'deSelectConversation',
      'assignAgent',
      'assignTeam',
      'assignLabels',
      'removeLabels',
      'updateConversationStatus',
      'toggleContextMenu',
      'markAsUnread',
      'markAsRead',
      'assignPriority',
      'deleteConversation',
    ].map(chave => [chave, vi.fn()])
  );
  provides.isConversationSelected = () => false;
  if (fixadasNaLista) provides[CHAVE_DAS_FIXADAS] = fixadasNaLista;
  const wrapper = shallowMount(ConversationItem, {
    props: { source: { id: 7, inbox_id: 1, meta: {} }, showExpanded },
    global: {
      plugins: [router, store],
      provide: provides,
      stubs: {
        ConversationCard: CartaoStub,
        CardDaConversa: CardStub,
        ConversationCardExpanded: true,
        ContextMenu: { name: 'ContextMenu', template: '<div><slot /></div>' },
      },
    },
  });
  return { wrapper, router, toggleContextMenu: provides.toggleContextMenu };
};

describe('ConversationItem (#1883)', () => {
  let abrir;
  beforeEach(() => {
    window.chatwootConfig = { hostURL: 'https://painel.test' };
    abrir = vi.spyOn(window, 'open').mockImplementation(() => null);
  });
  afterEach(() => abrir.mockRestore());

  it('Ctrl/Cmd+clique na lista filtrada abre a outra aba com o link', async () => {
    const { wrapper } = await montar(
      '/app/accounts/1/dashboard?da_ia=1&esperando_min=30'
    );

    await wrapper.find('button').trigger('click', { ctrlKey: true });

    expect(abrir).toHaveBeenCalledWith(
      'https://painel.test/app/accounts/1/conversations/7?da_ia=1&esperando_min=30',
      '_blank',
      'noopener,noreferrer'
    );
  });

  it('sem o filtro, Ctrl/Cmd+clique abre a conversa sem nada a mais', async () => {
    const { wrapper } = await montar('/app/accounts/1/dashboard');

    await wrapper.find('button').trigger('click', { metaKey: true });

    expect(abrir).toHaveBeenCalledWith(
      'https://painel.test/app/accounts/1/conversations/7',
      '_blank',
      'noopener,noreferrer'
    );
  });

  it('clique normal na lista filtrada abre a conversa com o link (a guarda leva)', async () => {
    const { wrapper, router } = await montar(
      '/app/accounts/1/dashboard?da_ia=1'
    );

    await wrapper.find('button').trigger('click');
    await vi.waitFor(() =>
      expect(router.currentRoute.value.name).toBe('inbox_conversation')
    );

    expect(router.currentRoute.value.query).toEqual({ da_ia: '1' });
    expect(abrir).not.toHaveBeenCalled();
  });
});

describe('ConversationItem com a chave lista_quem_espera (#2202)', () => {
  it('desligada: o cartão de sempre', async () => {
    const { wrapper } = await montar('/app/accounts/1/dashboard');

    expect(wrapper.findComponent({ name: 'ConversationCard' }).exists()).toBe(
      true
    );
    expect(wrapper.findComponent({ name: 'CardDaConversa' }).exists()).toBe(
      false
    );
  });

  it('ligada: o item novo, com a conversa e a seleção de sempre', async () => {
    const { wrapper } = await montar('/app/accounts/1/dashboard', {
      listaNova: true,
    });

    const card = wrapper.findComponent({ name: 'CardDaConversa' });
    expect(card.exists()).toBe(true);
    expect(card.props('chat')).toEqual({ id: 7, inbox_id: 1, meta: {} });
    expect(card.props('selectable')).toBe(true);
    expect(wrapper.findComponent({ name: 'ConversationCard' }).exists()).toBe(
      false
    );
  });

  it('layout expandido salvo e chave ligada: o item novo, condensado', async () => {
    const { wrapper } = await montar('/app/accounts/1/dashboard', {
      listaNova: true,
      showExpanded: true,
    });
    expect(wrapper.findComponent({ name: 'CardDaConversa' }).exists()).toBe(
      true
    );
    expect(
      wrapper.findComponent({ name: 'ConversationCardExpanded' }).exists()
    ).toBe(false);
  });

  it('layout expandido salvo e chave desligada: o card expandido, como na main', async () => {
    const { wrapper } = await montar('/app/accounts/1/dashboard', {
      showExpanded: true,
    });
    expect(
      wrapper.findComponent({ name: 'ConversationCardExpanded' }).exists()
    ).toBe(true);
    expect(wrapper.findComponent({ name: 'CardDaConversa' }).exists()).toBe(
      false
    );
  });
});

describe('ConversationItem: fixar (#3363)', () => {
  const INICIO = '/app/accounts/1/dashboard';
  const card = wrapper => wrapper.findComponent({ name: 'CardDaConversa' });
  const menu = wrapper =>
    wrapper.findComponent('conversation-context-menu-stub');
  const comFixadas = (...ids) => ({
    fixadas: ref(new Set(ids)),
    trocar: vi.fn(),
  });
  const abrirMenu = async wrapper => {
    card(wrapper).vm.$emit('opcoes', 120, 80);
    await flushPromises();
    return menu(wrapper);
  };

  it('os pontinhos abrem o menu onde estão, e fixar troca só esta conversa e fecha', async () => {
    const fixadasNaLista = comFixadas();
    const { wrapper } = await montar(INICIO, {
      listaNova: true,
      fixadasNaLista,
    });
    const aberto = await abrirMenu(wrapper);
    expect(
      wrapper.findComponent({ name: 'ContextMenu' }).attributes()
    ).toMatchObject({ x: '120', y: '80' });
    expect(card(wrapper).props('menuAberto')).toBe(true);
    expect(aberto.props()).toMatchObject({ podeFixar: true, fixada: false });

    aberto.vm.$emit('trocarFixacao');
    await flushPromises();

    expect(fixadasNaLista.trocar).toHaveBeenCalledExactlyOnceWith(7);
    expect(menu(wrapper).exists()).toBe(false);
    // Ao fechar o menu e depois de gravar.
    await vi.waitFor(() => expect(focarOpcoes).toHaveBeenCalledTimes(2));
  });

  it('o foco volta aos pontinhos da conversa também depois que ela muda de lugar', async () => {
    let gravou;
    const fixadasNaLista = {
      ...comFixadas(),
      trocar: () =>
        new Promise(resolve => {
          gravou = resolve;
        }),
    };
    const { wrapper } = await montar(INICIO, {
      listaNova: true,
      fixadasNaLista,
    });
    (await abrirMenu(wrapper)).vm.$emit('trocarFixacao');
    await vi.waitFor(() => expect(focarOpcoes).toHaveBeenCalledOnce());

    gravou();
    await flushPromises();

    expect(focarOpcoes).toHaveBeenCalledTimes(2);
  });

  it('com o menu aberto, os pontinhos fecham', async () => {
    const { wrapper } = await montar(INICIO, {
      listaNova: true,
      fixadasNaLista: comFixadas(),
    });
    expect((await abrirMenu(wrapper)).exists()).toBe(true);
    expect((await abrirMenu(wrapper)).exists()).toBe(false);
    await vi.waitFor(() => expect(focarOpcoes).toHaveBeenCalledOnce());
  });

  it('a conversa some com o menu aberto: a lista volta a rolar', async () => {
    const { wrapper, toggleContextMenu } = await montar(INICIO, {
      listaNova: true,
      fixadasNaLista: comFixadas(),
    });
    await abrirMenu(wrapper);
    expect(toggleContextMenu).toHaveBeenLastCalledWith(true);

    wrapper.unmount();

    expect(toggleContextMenu).toHaveBeenLastCalledWith(false);
  });

  it('a conversa some sem menu aberto: não mexe no menu de outra', async () => {
    const { wrapper, toggleContextMenu } = await montar(INICIO, {
      listaNova: true,
      fixadasNaLista: comFixadas(),
    });

    wrapper.unmount();

    expect(toggleContextMenu).not.toHaveBeenCalled();
  });

  it('a fixada chega ao card e ao menu', async () => {
    const { wrapper } = await montar(INICIO, {
      listaNova: true,
      fixadasNaLista: comFixadas(7, 8),
    });
    expect(card(wrapper).props('fixada')).toBe(true);
    expect((await abrirMenu(wrapper)).props('fixada')).toBe(true);
  });

  it('quem só lê a conversa também fixa', async () => {
    const { wrapper } = await montar(INICIO, {
      listaNova: true,
      podeOperar: false,
      fixadasNaLista: comFixadas(),
    });
    expect((await abrirMenu(wrapper)).props()).toMatchObject({
      podeFixar: true,
      allowedOptions: ['open-new-tab', 'copy-link'],
    });
  });

  it('fora da lista de conversas (histórico do contato), não oferece fixar', async () => {
    const { wrapper } = await montar(INICIO, { listaNova: true });
    expect(card(wrapper).props('fixada')).toBe(false);
    expect((await abrirMenu(wrapper)).props('podeFixar')).toBe(false);
  });
});
