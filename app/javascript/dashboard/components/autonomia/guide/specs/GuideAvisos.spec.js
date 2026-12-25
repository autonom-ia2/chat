import { ref, nextTick } from 'vue';
import { mount, flushPromises } from '@vue/test-utils';

// #935 — a bolinha com o número de avisos novos (AC-I11): conta pela API e pelo
// ActionCable, mostra no botão do Guia e, ao abrir, traz os avisos para a conversa
// e marca como vistos. O estado dos avisos é do módulo, então cada teste importa
// tudo de novo (`vi.resetModules`).

const papel = ref('administrator');
const permissoes = ref([]);
vi.mock('dashboard/composables/store', () => ({
  useMapGetter: getter => {
    if (getter === 'getCurrentRole') return papel;
    if (getter === 'getCurrentAccountId') return ref(1);
    if (getter === 'getCurrentUser')
      return ref({ accounts: [{ id: 1, permissions: permissoes.value }] });
    if (getter === 'accounts/getAccount') {
      return ref(() => ({ autonomia_guide_available: true }));
    }
    return ref(() => true);
  },
}));
const painelAberto = ref(false);
vi.mock('dashboard/composables/useUISettings', () => ({
  useUISettings: () => ({ uiSettings: ref({}), updateUISettings: vi.fn() }),
}));
vi.mock('dashboard/composables/usePainelDoGuia', () => ({
  usePainelDoGuia: () => ({
    aberto: painelAberto,
    abrir: vi.fn(),
    fechar: vi.fn(),
  }),
}));
vi.mock('vue-i18n', () => ({
  useI18n: () => ({
    t: (chave, params) => (params ? `${chave}:${params.count}` : chave),
  }),
}));
vi.mock('vue-router', () => ({
  NavigationFailureType: {},
  isNavigationFailure: () => false,
  useRoute: () => ({ name: 'home', meta: {} }),
  useRouter: () => ({
    resolve: () => ({ matched: [{}] }),
    currentRoute: { value: { path: '/app/accounts/1/dashboard' } },
    push: vi.fn(),
    afterEach: () => () => {},
  }),
}));
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountScopedRoute: (name, params) => ({ name, params }),
  }),
}));
vi.mock('dashboard/api/centralDeAjuda', () => ({
  default: { get: vi.fn(() => Promise.resolve({ data: { capitulos: [] } })) },
}));
vi.mock('dashboard/api/autonomiaGuide', () => ({
  default: {
    avisos: vi.fn(),
    marcarAviso: vi.fn(() => Promise.resolve({})),
    conversas: vi.fn(() => Promise.resolve({ data: { conversas: [] } })),
    conversa: vi.fn(),
    conversaAtual: vi.fn(() => Promise.resolve({ data: {} })),
    chat: vi.fn(),
    resposta: vi.fn(),
  },
}));

const turnoDeAviso = (id, texto) => ({
  pedido_id: `aviso-${id}`,
  pergunta: '',
  status: 'done',
  resposta: texto,
  navegacoes: [],
  artigos: [],
  aviso_id: id,
  criado_em: '2026-10-04T10:00:00Z',
});

const carregarModulos = async () => {
  vi.resetModules();
  const API = (await import('dashboard/api/autonomiaGuide')).default;
  const { emitter } = await import('shared/helpers/mitt');
  const { BUS_EVENTS } = await import('shared/constants/busEvents');
  const { useAvisosDoGuia } = await import('../useAvisosDoGuia');
  return { API, emitter, BUS_EVENTS, useAvisosDoGuia };
};

const comDoisNovos = API =>
  API.avisos.mockResolvedValue({
    data: { avisos: [{ id: 7 }, { id: 8 }], novos: 2 },
  });

// O navegador diz quais cartões estão dentro da parte da conversa que aparece.
const foraDaVista = new Set();
const observadores = [];
class ObservadorDeTeste {
  constructor(avisar) {
    this.avisar = avisar;
    this.alvos = new Set();
    observadores.push(this);
  }

  observe(alvo) {
    this.alvos.add(alvo);
    this.contar();
  }

  contar() {
    this.avisar(
      [...this.alvos].map(target => ({
        target,
        isIntersecting: !foraDaVista.has(target.dataset.avisoId),
      }))
    );
  }

  unobserve(alvo) {
    this.alvos.delete(alvo);
  }

  disconnect() {
    this.alvos.clear();
  }
}
window.IntersectionObserver = ObservadorDeTeste;
beforeEach(() => foraDaVista.clear());

describe('avisos do Guia', () => {
  beforeEach(() => {
    papel.value = 'administrator';
    painelAberto.value = false;
    vi.clearAllMocks();
  });

  describe('GuideDot', () => {
    it('sem número é o ponto; com número mostra a contagem, até 9+', async () => {
      const GuideDot = (await import('../GuideDot.vue')).default;

      expect(mount(GuideDot).find('[data-guia-numero]').exists()).toBe(false);
      expect(mount(GuideDot, { props: { numero: 2 } }).text()).toBe('2');
      expect(mount(GuideDot, { props: { numero: 12 } }).text()).toBe('9+');
    });
  });

  describe('useAvisosDoGuia', () => {
    it('o administrador recebe a contagem dos novos, uma busca só', async () => {
      const { API, useAvisosDoGuia } = await carregarModulos();
      comDoisNovos(API);
      const avisos = useAvisosDoGuia();

      await avisos.carregar();
      await avisos.carregar();

      expect(API.avisos).toHaveBeenCalledTimes(1);
      expect(API.avisos).toHaveBeenCalledWith('novo');
      expect(avisos.quantidade.value).toBe(2);
    });

    it('quem vê os custos da conta por função também recebe a contagem', async () => {
      papel.value = 'agent';
      permissoes.value = ['financial_view', 'custom_role'];
      const { API, useAvisosDoGuia } = await carregarModulos();
      comDoisNovos(API);
      const avisos = useAvisosDoGuia();

      await avisos.carregar();

      expect(avisos.quantidade.value).toBe(2);
    });

    it('agente comum não busca aviso nenhum', async () => {
      papel.value = 'agent';
      permissoes.value = ['agent'];
      const { API, useAvisosDoGuia } = await carregarModulos();
      const avisos = useAvisosDoGuia();

      await avisos.carregar();

      expect(API.avisos).not.toHaveBeenCalled();
      expect(avisos.quantidade.value).toBe(0);
    });

    it('o aviso que chega pelo ActionCable sobe o número sem recarregar', async () => {
      const { API, emitter, BUS_EVENTS, useAvisosDoGuia } =
        await carregarModulos();
      comDoisNovos(API);
      const avisos = useAvisosDoGuia();
      await avisos.carregar();

      emitter.emit(BUS_EVENTS.GUIDE_AVISO_CREATED, { id: 9, account_id: 1 });
      emitter.emit(BUS_EVENTS.GUIDE_AVISO_CREATED, { id: 9, account_id: 1 });

      expect(avisos.quantidade.value).toBe(3);
    });

    it('marca como visto só o que apareceu e avisa o servidor', async () => {
      const { API, useAvisosDoGuia } = await carregarModulos();
      comDoisNovos(API);
      const avisos = useAvisosDoGuia();
      await avisos.carregar();

      await avisos.marcarVistos([7]);

      expect(avisos.quantidade.value).toBe(1);
      expect(API.marcarAviso.mock.calls).toEqual([[7, 'visto']]);
    });
  });

  describe('botão do Guia', () => {
    it('com 2 avisos novos, a bolinha mostra 2 e o nome do botão diz quantos', async () => {
      const { API } = await carregarModulos();
      comDoisNovos(API);
      const Launcher = (await import('../AutonomiaGuideLauncher.vue')).default;

      const wrapper = mount(Launcher, { global: { mocks: { $t: k => k } } });
      await flushPromises();

      expect(wrapper.get('[data-guia-numero]').text()).toBe('2');
      expect(wrapper.get('[data-guia-abrir]').attributes('aria-label')).toBe(
        'AUTONOMIA_GUIDE.AVISOS.LAUNCHER_LABEL:2'
      );
      wrapper.unmount();
    });

    it('na barra lateral também', async () => {
      const { API } = await carregarModulos();
      comDoisNovos(API);
      const Entrada = (await import('../GuideSidebarEntry.vue')).default;

      const wrapper = mount(Entrada, {
        global: {
          mocks: { $t: k => k },
          stubs: { TeleportWithDirection: true },
        },
      });
      await flushPromises();

      expect(wrapper.get('[data-guia-numero]').text()).toBe('2');
      expect(wrapper.get('[data-guia-abrir]').attributes('aria-label')).toBe(
        'AUTONOMIA_GUIDE.AVISOS.LAUNCHER_LABEL:2'
      );
      wrapper.unmount();
    });
  });

  describe('painel', () => {
    it('ao abrir, os 2 avisos aparecem como turnos do Guia e viram vistos', async () => {
      const { API, useAvisosDoGuia } = await carregarModulos();
      comDoisNovos(API);
      API.conversaAtual.mockResolvedValue({
        data: {
          id: 3,
          titulo: 'Avisos',
          turnos: [
            turnoDeAviso(7, 'Conexão caída: 1 agora.'),
            turnoDeAviso(8, 'Automação: 41 agora.'),
          ],
        },
      });
      const avisos = useAvisosDoGuia();
      await avisos.carregar();
      painelAberto.value = true;
      const Container = (await import('../AutonomiaGuideContainer.vue'))
        .default;

      const wrapper = mount(Container, {
        attachTo: document.body,
        global: {
          mocks: { $t: k => k },
          directives: { onClickOutside: {}, dompurifyHtml: {} },
        },
      });
      await flushPromises();
      await nextTick();

      expect(API.conversaAtual).toHaveBeenCalled();
      expect(wrapper.findAll('[data-aviso]')).toHaveLength(2);
      // O aviso é fala do Guia: nenhum balão de pergunta vazio.
      const { useAutonomiaGuideStore } = await import(
        'dashboard/store/modules/autonomiaGuide'
      );
      expect(
        useAutonomiaGuideStore().messages.map(m => [m.message_type, m.aviso])
      ).toEqual([
        ['assistant', { id: 7 }],
        ['assistant', { id: 8 }],
      ]);
      expect(API.marcarAviso).toHaveBeenCalledWith(7, 'visto');
      expect(API.marcarAviso).toHaveBeenCalledWith(8, 'visto');
      expect(avisos.quantidade.value).toBe(0);
      wrapper.unmount();
    });

    const abrirPainel = async (API, conversa) => {
      API.conversaAtual.mockResolvedValue({ data: conversa });
      painelAberto.value = true;
      const Container = (await import('../AutonomiaGuideContainer.vue'))
        .default;
      const wrapper = mount(Container, {
        attachTo: document.body,
        global: {
          mocks: { $t: k => k },
          directives: { onClickOutside: {}, dompurifyHtml: {} },
        },
      });
      await flushPromises();
      await nextTick();
      return wrapper;
    };
    const chegarAviso = async (emitter, BUS_EVENTS, id) => {
      emitter.emit(BUS_EVENTS.GUIDE_AVISO_CREATED, { id, account_id: 1 });
      await flushPromises();
      await nextTick();
    };
    const PERGUNTA = {
      ...turnoDeAviso(null, 'Vá em Etiquetas.'),
      pedido_id: 'p1',
      pergunta: 'Como crio uma etiqueta?',
      aviso_id: null,
    };

    // #4084 (3.5) — aviso só conta como visto quando apareceu, e não troca a
    // conversa que a pessoa lia.
    it('se a conversa não abre, os avisos continuam contando', async () => {
      const { API, useAvisosDoGuia } = await carregarModulos();
      comDoisNovos(API);
      const avisos = useAvisosDoGuia();
      await avisos.carregar();
      API.conversaAtual.mockRejectedValue(new Error('sem rede'));
      painelAberto.value = true;
      const Container = (await import('../AutonomiaGuideContainer.vue'))
        .default;
      const wrapper = mount(Container, {
        global: {
          mocks: { $t: k => k },
          directives: { onClickOutside: {}, dompurifyHtml: {} },
        },
      });
      await flushPromises();

      expect(API.marcarAviso).not.toHaveBeenCalled();
      expect(avisos.quantidade.value).toBe(2);
      wrapper.unmount();
    });

    it('aviso de outra conversa não troca a que a pessoa lê, e segue contando', async () => {
      const { API, emitter, BUS_EVENTS, useAvisosDoGuia } =
        await carregarModulos();
      API.avisos.mockResolvedValue({ data: { avisos: [], novos: 0 } });
      const avisos = useAvisosDoGuia();
      await avisos.carregar();
      const wrapper = await abrirPainel(API, { id: 3, turnos: [PERGUNTA] });
      API.conversaAtual.mockResolvedValue({
        data: { id: 4, turnos: [turnoDeAviso(9, 'Conexão caída.')] },
      });

      await chegarAviso(emitter, BUS_EVENTS, 9);

      expect(wrapper.findAll('[data-aviso]')).toHaveLength(0);
      expect(wrapper.text()).toContain('Como crio uma etiqueta?');
      expect(API.marcarAviso).not.toHaveBeenCalled();
      expect(avisos.quantidade.value).toBe(1);
      wrapper.unmount();
    });

    it('tocar no aviso com o Guia aberto em outra conversa mostra o aviso', async () => {
      const { API, emitter, BUS_EVENTS, useAvisosDoGuia } =
        await carregarModulos();
      API.avisos.mockResolvedValue({ data: { avisos: [], novos: 0 } });
      const avisos = useAvisosDoGuia();
      await avisos.carregar();
      const wrapper = await abrirPainel(API, { id: 3, turnos: [PERGUNTA] });
      API.conversaAtual.mockResolvedValue({
        data: { id: 4, turnos: [turnoDeAviso(9, 'Conexão caída.')] },
      });
      await chegarAviso(emitter, BUS_EVENTS, 9);
      expect(wrapper.findAll('[data-aviso]')).toHaveLength(0);

      avisos.abrirNoAviso();
      await flushPromises();
      await nextTick();

      expect(wrapper.findAll('[data-aviso]')).toHaveLength(1);
      expect(API.marcarAviso).toHaveBeenCalledWith(9, 'visto');
      wrapper.unmount();
    });

    it('tocar no aviso no meio de uma resposta mostra o aviso quando ela chega', async () => {
      const { API, emitter, BUS_EVENTS, useAvisosDoGuia } =
        await carregarModulos();
      API.avisos.mockResolvedValue({ data: { avisos: [], novos: 0 } });
      const avisos = useAvisosDoGuia();
      await avisos.carregar();
      const wrapper = await abrirPainel(API, { id: 3, turnos: [PERGUNTA] });
      let falhar;
      API.chat.mockReturnValue(
        new Promise((_, rejeitar) => {
          falhar = rejeitar;
        })
      );
      wrapper.getComponent({ name: 'GuideComposer' }).props('onSend')('Oi');
      await flushPromises();
      expect(API.chat).toHaveBeenCalledTimes(1);
      API.conversaAtual.mockResolvedValue({
        data: { id: 3, turnos: [PERGUNTA, turnoDeAviso(9, 'Conexão caída.')] },
      });
      await chegarAviso(emitter, BUS_EVENTS, 9);

      avisos.abrirNoAviso();
      await flushPromises();
      expect(wrapper.findAll('[data-aviso]')).toHaveLength(0);

      falhar(new Error('sem rede'));
      await flushPromises();
      await flushPromises();
      expect(wrapper.findAll('[data-aviso]')).toHaveLength(1);
      expect(wrapper.text()).toContain('Oi');
      wrapper.unmount();
    });

    it('tocou no aviso e depois escolheu outra conversa: fica na que escolheu', async () => {
      const { API, emitter, BUS_EVENTS, useAvisosDoGuia } =
        await carregarModulos();
      API.avisos.mockResolvedValue({ data: { avisos: [], novos: 0 } });
      const avisos = useAvisosDoGuia();
      await avisos.carregar();
      const wrapper = await abrirPainel(API, { id: 3, turnos: [PERGUNTA] });
      API.chat.mockReturnValue(new Promise(() => {}));
      wrapper.getComponent({ name: 'GuideComposer' }).props('onSend')('Oi');
      await flushPromises();
      API.conversaAtual.mockResolvedValue({
        data: { id: 3, turnos: [PERGUNTA, turnoDeAviso(9, 'Conexão caída.')] },
      });
      await chegarAviso(emitter, BUS_EVENTS, 9);
      avisos.abrirNoAviso();
      await flushPromises();

      API.conversa.mockResolvedValue({
        data: { id: 5, turnos: [{ ...PERGUNTA, pergunta: 'A escolhida' }] },
      });
      wrapper.getComponent({ name: 'GuideHeader' }).vm.$emit('historico');
      await flushPromises();
      wrapper.getComponent({ name: 'GuideHistorico' }).vm.$emit('abrir', 5);
      await flushPromises();
      await flushPromises();

      expect(wrapper.text()).toContain('A escolhida');
      expect(wrapper.text()).not.toContain('Conexão caída.');
      wrapper.unmount();
    });

    it('tocou no aviso enquanto outra conversa abria: o aviso aparece quando ela chega', async () => {
      const { API, emitter, BUS_EVENTS, useAvisosDoGuia } =
        await carregarModulos();
      API.avisos.mockResolvedValue({ data: { avisos: [], novos: 0 } });
      const avisos = useAvisosDoGuia();
      await avisos.carregar();
      const wrapper = await abrirPainel(API, { id: 3, turnos: [PERGUNTA] });
      API.conversaAtual.mockResolvedValue({
        data: { id: 3, turnos: [PERGUNTA, turnoDeAviso(9, 'Conexão caída.')] },
      });
      let chegar;
      API.conversa.mockReturnValue(
        new Promise(resolve => {
          chegar = resolve;
        })
      );
      wrapper.getComponent({ name: 'GuideHeader' }).vm.$emit('historico');
      await flushPromises();
      wrapper.getComponent({ name: 'GuideHistorico' }).vm.$emit('abrir', 5);
      await flushPromises();
      await chegarAviso(emitter, BUS_EVENTS, 9);

      avisos.abrirNoAviso();
      await flushPromises();
      chegar({
        data: { id: 5, turnos: [{ ...PERGUNTA, pergunta: 'A escolhida' }] },
      });
      await flushPromises();
      await flushPromises();

      expect(wrapper.findAll('[data-aviso]')).toHaveLength(1);
      wrapper.unmount();
    });

    it('tocou no aviso na primeira pergunta e depois em conversa nova: a tela fica limpa', async () => {
      const { API, emitter, BUS_EVENTS, useAvisosDoGuia } =
        await carregarModulos();
      API.avisos.mockResolvedValue({ data: { avisos: [], novos: 0 } });
      const avisos = useAvisosDoGuia();
      await avisos.carregar();
      const wrapper = await abrirPainel(API, {});
      API.chat.mockReturnValue(new Promise(() => {}));
      wrapper.getComponent({ name: 'GuideComposer' }).props('onSend')('Oi');
      await flushPromises();
      API.conversaAtual.mockResolvedValue({
        data: { id: 3, turnos: [PERGUNTA, turnoDeAviso(9, 'Conexão caída.')] },
      });
      await chegarAviso(emitter, BUS_EVENTS, 9);
      avisos.abrirNoAviso();
      await flushPromises();

      expect(wrapper.text()).toContain('Oi');

      wrapper.getComponent({ name: 'GuideHeader' }).vm.$emit('reset');
      await flushPromises();
      await flushPromises();

      expect(wrapper.text()).not.toContain('Oi');
      expect(wrapper.text()).not.toContain('Conexão caída.');
      wrapper.unmount();
    });

    it('reabrir com a busca falhando não apaga a pergunta que não saiu', async () => {
      const { API, emitter, BUS_EVENTS, useAvisosDoGuia } =
        await carregarModulos();
      API.avisos.mockResolvedValue({ data: { avisos: [], novos: 0 } });
      await useAvisosDoGuia().carregar();
      const wrapper = await abrirPainel(API, { id: 3, turnos: [PERGUNTA] });
      const { useAutonomiaGuideStore } = await import(
        'dashboard/store/modules/autonomiaGuide'
      );
      useAutonomiaGuideStore().addUserMessage('A que não saiu');
      painelAberto.value = false;
      await nextTick();
      await chegarAviso(emitter, BUS_EVENTS, 9);
      API.conversaAtual
        .mockRejectedValueOnce(new Error('sem rede'))
        .mockResolvedValue({
          data: {
            id: 3,
            turnos: [PERGUNTA, turnoDeAviso(9, 'Conexão caída.')],
          },
        });

      painelAberto.value = true;
      await flushPromises();
      expect(wrapper.text()).toContain('A que não saiu');

      // Tocou de novo: agora a rede voltou.
      useAvisosDoGuia().abrirNoAviso();
      await flushPromises();
      await flushPromises();
      expect(wrapper.text()).toContain('A que não saiu');
      expect(wrapper.findAll('[data-aviso]')).toHaveLength(1);
      wrapper.unmount();
    });

    it('a busca lenta do aviso não troca a conversa aberta nesse meio tempo', async () => {
      const { API, emitter, BUS_EVENTS, useAvisosDoGuia } =
        await carregarModulos();
      API.avisos.mockResolvedValue({ data: { avisos: [], novos: 0 } });
      await useAvisosDoGuia().carregar();
      const wrapper = await abrirPainel(API, { id: 3, turnos: [PERGUNTA] });
      painelAberto.value = false;
      await nextTick();
      await chegarAviso(emitter, BUS_EVENTS, 9);
      let entregar;
      API.conversaAtual.mockReturnValue(
        new Promise(resolve => {
          entregar = resolve;
        })
      );
      API.conversa.mockResolvedValue({
        data: { id: 5, turnos: [{ ...PERGUNTA, pergunta: 'A escolhida' }] },
      });
      painelAberto.value = true;
      await nextTick();

      wrapper.getComponent({ name: 'GuideHeader' }).vm.$emit('historico');
      await flushPromises();
      wrapper.getComponent({ name: 'GuideHistorico' }).vm.$emit('abrir', 5);
      await flushPromises();
      entregar({
        data: { id: 3, turnos: [PERGUNTA, turnoDeAviso(9, 'Conexão caída.')] },
      });
      await flushPromises();

      expect(wrapper.text()).toContain('A escolhida');
      expect(wrapper.text()).not.toContain('Conexão caída.');
      wrapper.unmount();
    });

    it('aviso da mesma conversa entra no fim dela e vira visto', async () => {
      const { API, emitter, BUS_EVENTS, useAvisosDoGuia } =
        await carregarModulos();
      API.avisos.mockResolvedValue({ data: { avisos: [], novos: 0 } });
      const avisos = useAvisosDoGuia();
      await avisos.carregar();
      const wrapper = await abrirPainel(API, { id: 3, turnos: [PERGUNTA] });
      API.conversaAtual.mockResolvedValue({
        data: { id: 3, turnos: [PERGUNTA, turnoDeAviso(9, 'Conexão caída.')] },
      });

      await chegarAviso(emitter, BUS_EVENTS, 9);

      expect(wrapper.text()).toContain('Como crio uma etiqueta?');
      expect(wrapper.findAll('[data-aviso]')).toHaveLength(1);
      expect(API.marcarAviso).toHaveBeenCalledWith(9, 'visto');
      expect(avisos.quantidade.value).toBe(0);
      wrapper.unmount();
    });

    it.each([
      ['relendo mais acima, fica onde estava', 150, 150],
      ['no fim da conversa, acompanha o aviso', 580, 564],
    ])('aviso que chega sozinho: %s', async (_, antes, depois) => {
      const { API, emitter, BUS_EVENTS, useAvisosDoGuia } =
        await carregarModulos();
      API.avisos.mockResolvedValue({ data: { avisos: [], novos: 0 } });
      await useAvisosDoGuia().carregar();
      const wrapper = await abrirPainel(API, { id: 3, turnos: [PERGUNTA] });
      API.conversaAtual.mockResolvedValue({
        data: { id: 3, turnos: [PERGUNTA, turnoDeAviso(9, 'Conexão caída.')] },
      });
      const lista = wrapper.get('[role="log"]').element;
      Object.defineProperty(lista, 'scrollHeight', { value: 1000 });
      Object.defineProperty(lista, 'clientHeight', { value: 400 });
      lista.scrollTop = antes;

      await chegarAviso(emitter, BUS_EVENTS, 9);

      expect(wrapper.findAll('[data-aviso]')).toHaveLength(1);
      expect(lista.scrollTop).toBe(depois);
      wrapper.unmount();
    });

    // #4086 — o painel abre sozinho para a pessoa confirmar o que pediu falando: o
    // aviso não pode tirar da frente o botão que a voz manda tocar.
    describe('na conversa por voz', () => {
      const { mediaDevices } = navigator;
      let desligar;
      const ligarVoz = async () => {
        Object.defineProperty(navigator, 'mediaDevices', {
          configurable: true,
          value: { getUserMedia: () => new Promise(() => {}) },
        });
        const { useVozDoGuia } = await import('../voz/useVozDoGuia');
        const voz = useVozDoGuia();
        desligar = voz.desligar;
        voz.conversar();
      };
      const DO_AVISO = { id: 4, turnos: [turnoDeAviso(9, 'Conexão caída.')] };

      afterEach(() => {
        desligar();
        Object.defineProperty(navigator, 'mediaDevices', {
          configurable: true,
          value: mediaDevices,
        });
      });

      it('o painel abre na conversa dela, mesmo com aviso esperando', async () => {
        const { API, useAvisosDoGuia } = await carregarModulos();
        API.avisos.mockResolvedValue({
          data: { avisos: [{ id: 9 }], novos: 1 },
        });
        const avisos = useAvisosDoGuia();
        await avisos.carregar();
        const { useAutonomiaGuideStore } = await import(
          'dashboard/store/modules/autonomiaGuide'
        );
        useAutonomiaGuideStore().addUserMessage('Dispara a campanha');
        await ligarVoz();
        const wrapper = await abrirPainel(API, DO_AVISO);

        expect(wrapper.text()).toContain('Dispara a campanha');
        expect(wrapper.findAll('[data-aviso]')).toHaveLength(0);
        expect(API.marcarAviso).not.toHaveBeenCalled();
        expect(avisos.quantidade.value).toBe(1);
        wrapper.unmount();
      });

      it('o aviso que chega com o painel aberto não entra na frente', async () => {
        const { API, emitter, BUS_EVENTS, useAvisosDoGuia } =
          await carregarModulos();
        API.avisos.mockResolvedValue({ data: { avisos: [], novos: 0 } });
        const avisos = useAvisosDoGuia();
        await avisos.carregar();
        const wrapper = await abrirPainel(API, { id: 3, turnos: [PERGUNTA] });
        API.conversaAtual.mockResolvedValue({
          data: { id: 3, turnos: [PERGUNTA, ...DO_AVISO.turnos] },
        });
        await ligarVoz();

        await chegarAviso(emitter, BUS_EVENTS, 9);

        expect(wrapper.text()).toContain('Como crio uma etiqueta?');
        expect(wrapper.findAll('[data-aviso]')).toHaveLength(0);
        expect(API.marcarAviso).not.toHaveBeenCalled();
        expect(avisos.quantidade.value).toBe(1);
        wrapper.unmount();
      });
    });

    it('a pergunta que não chegou ao servidor continua na tela, com "Tentar de novo"', async () => {
      const { API, emitter, BUS_EVENTS, useAvisosDoGuia } =
        await carregarModulos();
      API.avisos.mockResolvedValue({ data: { avisos: [], novos: 0 } });
      await useAvisosDoGuia().carregar();
      const wrapper = await abrirPainel(API, { id: 3, turnos: [PERGUNTA] });
      const { useAutonomiaGuideStore } = await import(
        'dashboard/store/modules/autonomiaGuide'
      );
      const store = useAutonomiaGuideStore();
      store.addUserMessage('A que não saiu');
      store.addAssistantMessage({
        content: 'falhou',
        repetir: 'A que não saiu',
      });
      API.conversaAtual.mockResolvedValue({
        data: { id: 3, turnos: [PERGUNTA, turnoDeAviso(9, 'Conexão caída.')] },
      });

      await chegarAviso(emitter, BUS_EVENTS, 9);

      expect(wrapper.text()).toContain('A que não saiu');
      expect(store.messages.some(m => m.repetir === 'A que não saiu')).toBe(
        true
      );
      expect(wrapper.findAll('[data-aviso]')).toHaveLength(1);
      wrapper.unmount();
    });

    it('aviso que ficou acima, fora da vista, só vira visto quando a pessoa chega nele', async () => {
      const { API, useAvisosDoGuia } = await carregarModulos();
      comDoisNovos(API);
      foraDaVista.add('7');
      const avisos = useAvisosDoGuia();
      await avisos.carregar();
      const wrapper = await abrirPainel(API, {
        id: 3,
        turnos: [turnoDeAviso(7, 'Primeiro.'), turnoDeAviso(8, 'Segundo.')],
      });

      expect(API.marcarAviso).toHaveBeenCalledWith(8, 'visto');
      expect(API.marcarAviso).not.toHaveBeenCalledWith(7, 'visto');
      expect(avisos.quantidade.value).toBe(1);

      foraDaVista.clear();
      observadores.forEach(observador => observador.contar());
      await flushPromises();
      expect(API.marcarAviso).toHaveBeenCalledWith(7, 'visto');
      expect(avisos.quantidade.value).toBe(0);
      wrapper.unmount();
    });

    it('quem escolheu outra conversa fica nela, mesmo com um aviso chegando na hora', async () => {
      const { API, emitter, BUS_EVENTS, useAvisosDoGuia } =
        await carregarModulos();
      API.avisos.mockResolvedValue({ data: { avisos: [], novos: 0 } });
      await useAvisosDoGuia().carregar();
      const wrapper = await abrirPainel(API, { id: 3, turnos: [PERGUNTA] });
      API.conversaAtual.mockResolvedValue({
        data: { id: 3, turnos: [PERGUNTA, turnoDeAviso(9, 'Conexão caída.')] },
      });
      let entregar;
      API.conversa.mockReturnValue(
        new Promise(resolve => {
          entregar = resolve;
        })
      );
      wrapper.getComponent({ name: 'GuideHeader' }).vm.$emit('historico');
      await flushPromises();
      wrapper.getComponent({ name: 'GuideHistorico' }).vm.$emit('abrir', 5);
      await nextTick();

      await chegarAviso(emitter, BUS_EVENTS, 9);
      entregar({
        data: { id: 5, turnos: [{ ...PERGUNTA, pergunta: 'A escolhida' }] },
      });
      await flushPromises();

      expect(wrapper.text()).toContain('A escolhida');
      expect(wrapper.text()).not.toContain('Conexão caída.');
      wrapper.unmount();
    });

    it('vale também para quem escolheu a partir de uma conversa nova', async () => {
      const { API, emitter, BUS_EVENTS, useAvisosDoGuia } =
        await carregarModulos();
      API.avisos.mockResolvedValue({ data: { avisos: [], novos: 0 } });
      await useAvisosDoGuia().carregar();
      const wrapper = await abrirPainel(API, {});
      API.conversaAtual.mockResolvedValue({
        data: { id: 3, turnos: [PERGUNTA, turnoDeAviso(9, 'Conexão caída.')] },
      });
      let entregar;
      API.conversa.mockReturnValue(
        new Promise(resolve => {
          entregar = resolve;
        })
      );
      wrapper.getComponent({ name: 'GuideHeader' }).vm.$emit('historico');
      await flushPromises();
      wrapper.getComponent({ name: 'GuideHistorico' }).vm.$emit('abrir', 5);
      await nextTick();

      await chegarAviso(emitter, BUS_EVENTS, 9);
      entregar({
        data: { id: 5, turnos: [{ ...PERGUNTA, pergunta: 'A escolhida' }] },
      });
      await flushPromises();

      expect(wrapper.text()).toContain('A escolhida');
      expect(wrapper.text()).not.toContain('Conexão caída.');
      wrapper.unmount();
    });

    // #4083 — a mensagem que ainda espera a foto só existe na tela.
    it.each(['marcarEsperando', 'marcarNaoEnviada'])(
      'com mensagem por sair (%s), o aviso entra sem apagar a mensagem',
      async marcar => {
        const { API, useAvisosDoGuia } = await carregarModulos();
        comDoisNovos(API);
        const { useAutonomiaGuideStore } = await import(
          'dashboard/store/modules/autonomiaGuide'
        );
        const store = useAutonomiaGuideStore();
        store[marcar](store.addUserMessage('usa este logo').id, true);
        await useAvisosDoGuia().carregar();

        const wrapper = await abrirPainel(API, {
          id: 3,
          turnos: [turnoDeAviso(7, 'Primeiro.'), turnoDeAviso(8, 'Segundo.')],
        });
        await flushPromises();

        expect(wrapper.text()).toContain('usa este logo');
        expect(wrapper.findAll('[data-aviso]')).toHaveLength(2);
        wrapper.unmount();
      }
    );
  });
});
