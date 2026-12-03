import { reactive } from 'vue';
import { createStore } from 'vuex';
import { enableAutoUnmount, flushPromises, mount } from '@vue/test-utils';
import ContextMenu from 'dashboard/components/ui/ContextMenu.vue';
import MenuDaConversa from 'dashboard/components/widgets/conversation/contextMenu/Index.vue';

// #3363 — "Fixar conversa" no menu, e o menu pelo teclado e no toque.
enableAutoUnmount(afterEach);

const store = createStore({
  getters: {
    'labels/getLabels': () => [
      { id: 1, title: 'atacado', color: '#111' },
      { id: 2, title: 'varejo', color: '#222' },
    ],
    'teams/getTeams': () => [],
    'inboxAssignableAgents/getUIFlags': () => ({ isFetching: false }),
    'inboxAssignableAgents/getAssignableAgents': () => () => [],
    getCurrentUser: () => ({ id: 1, accounts: [{ id: 1, role: 'agent' }] }),
    getCurrentAccountId: () => 1,
    getCurrentRole: () => 'agent',
    'accounts/isRTL': () => false,
    'accounts/getAccount': () => () => ({}),
  },
  actions: { 'inboxAssignableAgents/fetch': () => {} },
});

const montar = async (props = {}, { toque = false } = {}) => {
  window.matchMedia = vi.fn(consulta => ({
    matches: toque && consulta === '(hover: none)',
    addEventListener: () => {},
    removeEventListener: () => {},
  }));
  const aoTrocar = vi.fn();
  const aoFechar = vi.fn();
  const aoPriorizar = vi.fn();
  const wrapper = mount(
    {
      components: { ContextMenu, MenuDaConversa },
      setup: () => ({ props, aoTrocar, aoFechar, aoPriorizar }),
      template: `
        <ContextMenu :x="10" :y="10" tela-de-toque @close="aoFechar">
          <MenuDaConversa
            v-bind="props"
            @trocar-fixacao="aoTrocar"
            @assign-priority="aoPriorizar"
            @close="aoFechar"
          />
        </ContextMenu>`,
    },
    {
      attachTo: document.body,
      global: {
        plugins: [store],
        mocks: { $t: chave => chave },
        stubs: { TeleportWithDirection: { template: '<div><slot /></div>' } },
        components: { 'fluent-icon': { template: '<i />' } },
      },
    }
  );
  await flushPromises();
  await new Promise(resolve => {
    setTimeout(resolve);
  });
  return { wrapper, aoTrocar, aoFechar, aoPriorizar };
};

const base = { podeFixar: true, status: 'open', chatId: 7, inboxId: 1 };
const focado = () => document.activeElement;
const teclar = async (key, alvo = focado()) => {
  const evento = new KeyboardEvent('keydown', {
    key,
    bubbles: true,
    cancelable: true,
  });
  alvo.dispatchEvent(evento);
  await flushPromises();
  return evento;
};
const textos = wrapper =>
  wrapper
    .findAll('[role="menuitem"]')
    .filter(item => !item.element.closest('.submenu'))
    .map(item => item.find('p').text());
const prioridade = wrapper => wrapper.find('[data-submenu="priority"]');

describe('menu da conversa: fixar (#3363)', () => {
  it('é a primeira opção, e troca de nome quando a conversa já está fixada', async () => {
    const solta = await montar(base);
    expect(textos(solta.wrapper)[0]).toBe('LISTA_DE_CONVERSAS.FIXAR.FIXAR');
    await solta.wrapper.find('[data-item-fixar]').trigger('click');
    expect(solta.aoTrocar).toHaveBeenCalledOnce();

    const fixada = await montar({ ...base, fixada: true });
    expect(textos(fixada.wrapper)[0]).toBe(
      'LISTA_DE_CONVERSAS.FIXAR.DESAFIXAR'
    );
  });

  it('quem só lê a conversa vê fixar, abrir em nova aba e copiar o link, e mais nada', async () => {
    const { wrapper } = await montar({
      ...base,
      allowedOptions: ['open-new-tab', 'copy-link'],
    });
    expect(textos(wrapper)).toEqual([
      'LISTA_DE_CONVERSAS.FIXAR.FIXAR',
      'CONVERSATION.CARD_CONTEXT_MENU.OPEN_IN_NEW_TAB',
      'CONVERSATION.CARD_CONTEXT_MENU.COPY_LINK',
    ]);
  });

  it('onde não dá para fixar (histórico do contato), o menu é o de antes', async () => {
    const { wrapper } = await montar({
      ...base,
      podeFixar: false,
      allowedOptions: ['open-new-tab', 'copy-link'],
    });
    expect(wrapper.find('[data-item-fixar]').exists()).toBe(false);
    expect(textos(wrapper)).toHaveLength(2);
  });
});

describe('menu da conversa: teclado (#3363)', () => {
  it('abre com o foco no primeiro item; setas, Home e End andam e dão a volta', async () => {
    const { wrapper } = await montar(base);
    const primeiro = wrapper.find('[data-item-fixar]').element;
    expect(focado()).toBe(primeiro);

    await teclar('ArrowUp');
    expect(focado().textContent).toContain('COPY_LINK');
    await teclar('ArrowDown');
    expect(focado()).toBe(primeiro);
    await teclar('End');
    expect(focado().textContent).toContain('COPY_LINK');
    await teclar('Home');
    expect(focado()).toBe(primeiro);
  });

  it.each(['Enter', ' '])('"%s" aciona o item', async tecla => {
    const { aoTrocar } = await montar(base);
    const evento = await teclar(tecla);
    expect(aoTrocar).toHaveBeenCalledOnce();
    expect(evento.defaultPrevented).toBe(true);
  });

  it.each(['Enter', ' ', 'ArrowRight'])(
    '"%s" abre as opções de Prioridade e leva o foco para dentro',
    async tecla => {
      const { wrapper, aoPriorizar, aoFechar } = await montar(base);
      const item = prioridade(wrapper);
      expect(item.attributes('aria-expanded')).toBe('false');
      item.element.focus();

      await teclar(tecla);

      expect(item.attributes('aria-expanded')).toBe('true');
      expect(item.find('.submenu').element.contains(focado())).toBe(true);

      await teclar('Escape');
      expect(focado()).toBe(item.element);
      expect(item.attributes('aria-expanded')).toBe('false');
      expect(aoFechar).not.toHaveBeenCalled();

      await teclar(tecla);
      await teclar('ArrowLeft');
      expect(focado()).toBe(item.element);

      await teclar(tecla);
      await teclar('ArrowDown');
      await teclar('Enter');
      expect(aoPriorizar).toHaveBeenCalledWith('high');
    }
  );

  it('nas etiquetas, o foco vai para a busca: escrever não anda no menu, e a seta desce para a lista', async () => {
    const { wrapper } = await montar(base);
    const item = wrapper.find('[data-submenu="label"]');
    item.element.focus();
    await teclar('ArrowRight');
    const busca = focado();
    expect(busca.tagName).toBe('INPUT');

    const espaco = await teclar(' ');
    expect(espaco.defaultPrevented).toBe(false);
    await teclar('Home');
    expect(focado()).toBe(busca);

    await teclar('ArrowDown');
    expect(focado().textContent).toContain('atacado');
  });

  it('marcar etiqueta a leva para o começo da lista; o foco vai com ela, e o menu fica aberto', async () => {
    const props = reactive({ ...base, conversationLabels: [] });
    const { wrapper, aoFechar } = await montar(props);
    wrapper.find('[data-submenu="label"]').element.focus();
    await teclar('ArrowRight');
    await teclar('ArrowDown');
    await teclar('ArrowDown');
    const varejo = focado();
    expect(varejo.textContent).toContain('varejo');

    props.conversationLabels = ['varejo'];
    await flushPromises();

    const etiquetas = wrapper.findAll('.submenu [role="menuitem"]');
    expect(
      etiquetas
        .map(item => item.text())
        .filter(texto => ['atacado', 'varejo'].includes(texto))
    ).toEqual(['varejo', 'atacado']);
    expect(focado()).toBe(varejo);
    expect(aoFechar).not.toHaveBeenCalled();
  });

  it('opção sem nada dentro (time) é pulada', async () => {
    const { wrapper } = await montar(base);
    const time = wrapper.find('[data-submenu="team"]');
    expect(time.attributes('aria-disabled')).toBe('true');
    wrapper.find('[data-submenu="agent"]').element.focus();
    await teclar('ArrowDown');
    expect(focado()).not.toBe(time.element);
  });

  it.each(['Escape', 'Tab'])('%s fecha o menu', async tecla => {
    const { aoFechar } = await montar(base);
    await teclar(tecla);
    expect(aoFechar).toHaveBeenCalled();
  });
});

describe('menu da conversa: toque (#3363)', () => {
  const rolarAteAVista = vi.fn();
  beforeEach(() => {
    Element.prototype.scrollIntoView = rolarAteAVista;
  });
  afterEach(() => {
    delete Element.prototype.scrollIntoView;
  });

  it('tocar abre as opções, tocar de novo fecha, e uma aberta fecha a outra', async () => {
    const { wrapper } = await montar(base, { toque: true });
    const etiqueta = wrapper.find('[data-submenu="label"]');

    await prioridade(wrapper).trigger('click');
    expect(prioridade(wrapper).attributes('aria-expanded')).toBe('true');

    await etiqueta.trigger('click');
    expect(etiqueta.attributes('aria-expanded')).toBe('true');
    expect(prioridade(wrapper).attributes('aria-expanded')).toBe('false');

    await etiqueta.trigger('click');
    expect(etiqueta.attributes('aria-expanded')).toBe('false');
  });

  it('abrir leva as opções para a vista; fechar não rola', async () => {
    const { wrapper } = await montar(base, { toque: true });
    const agente = wrapper.find('[data-submenu="agent"]');
    await agente.trigger('click');
    await flushPromises();
    expect(rolarAteAVista.mock.contexts).toEqual([agente.element]);

    // Tocar num vazio dentro das opções não as fecha.
    await agente.find('.submenu').trigger('click');
    expect(agente.attributes('aria-expanded')).toBe('true');

    await agente.trigger('click');
    await flushPromises();
    expect(rolarAteAVista).toHaveBeenCalledOnce();
  });

  it('com mouse, o clique no item não prende as opções abertas', async () => {
    const { wrapper } = await montar(base);
    await prioridade(wrapper).trigger('click');
    expect(prioridade(wrapper).attributes('aria-expanded')).toBe('false');
    expect(wrapper.find('[data-fundo-do-menu]').exists()).toBe(false);
  });

  it('tocar fora fecha pelo fundo, sem chegar à conversa embaixo', async () => {
    const { wrapper, aoFechar } = await montar(base, { toque: true });
    const fundo = wrapper.find('[data-fundo-do-menu]');
    // Sem isto o menu perderia o foco e sumiria antes do clique, que cairia no card.
    const apertar = new MouseEvent('mousedown', { cancelable: true });
    fundo.element.dispatchEvent(apertar);
    expect(apertar.defaultPrevented).toBe(true);
    expect(aoFechar).not.toHaveBeenCalled();

    await fundo.trigger('click');
    expect(aoFechar).toHaveBeenCalled();
  });
});
