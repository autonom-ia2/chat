/* eslint-disable vue/one-component-per-file -- RouterLink de mentira e o embrulho do teste vivem aqui */
import { mount } from '@vue/test-utils';
import { computed, defineComponent, h, nextTick, reactive, ref } from 'vue';
import { hasPermissions } from 'dashboard/helper/permissionsHelper';
import { routes as rotasDoInicio } from 'dashboard/routes/dashboard/settings/inicio/inicio.routes';
import ForkSidebarNav from '../fork/ForkSidebarNav.vue';
import { mostrarNoMenu } from 'dashboard/components-next/onboarding/com-guia/menuQueNasce';

// Menu lateral novo (#1617): item da tela aberta marcado, gaveta do celular com foco preso e Esc,
// e Configurações para quem só cuida da IA do CRM.

const rota = reactive({
  path: '/crm_kanban_index',
  name: 'crm_kanban_index',
  fullPath: '/crm_kanban_index',
  params: {},
});
const estado = { chaves: ['administrator'] };
// #3719 PR 4: a conta, quem administra e o aviso da plataforma do cartão "Destaque no menu".
const cotacao = vi.hoisted(() => ({
  conta: {},
  admin: true,
  config: {},
  fechados: [],
  salvar: null,
}));
const larguras = vi.hoisted(() => ({
  salva: 240,
  atual: null,
  recolhido: null,
}));

// Permissão de cada tela; settings_inicio vem da rota real.
const META = {
  settings_inicio: rotasDoInicio[0].meta.permissions,
  crm_kanban_index: ['administrator', 'agent'],
  home: ['administrator', 'agent'],
  conversation_mentions: ['administrator', 'agent'],
  central_de_ajuda: ['administrator', 'agent', 'crm_manage_ai'],
  crm_handoff_settings_index: ['administrator', 'crm_manage_ai'],
  crm_calendar_index: ['administrator', 'agent'],
  autonomia_insurance_connections: ['administrator'],
  settings_booking: ['administrator', 'agent'],
  agent_reports_index: ['administrator', 'agent'],
  conversation_reports: ['administrator', 'agent'],
};

vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: chave => chave }) }));
vi.mock('vue-router', () => ({
  useRoute: () => rota,
  useRouter: () => ({ push: vi.fn() }),
}));
vi.mock('vuex', () => ({
  useStore: () => ({
    getters: {
      get 'globalConfig/get'() {
        return cotacao.config;
      },
    },
  }),
}));
vi.mock('dashboard/composables/store', async () => {
  const { ref: valor } = await import('vue');
  return { useMapGetter: () => valor(false) };
});
vi.mock('dashboard/composables/useAccount', async () => {
  const { computed: calculado, ref: valor } = await import('vue');
  // `cotacao.conta` não é reativa: o teste que troca a conta com o menu aberto avisa somando 1 aqui.
  cotacao.versao = valor(0);
  return {
    useAccount: () => ({
      accountScopedRoute: name => ({ name, params: {} }),
      currentAccount: calculado(
        () => cotacao.versao.value >= 0 && cotacao.conta
      ),
    }),
  };
});
vi.mock('dashboard/composables/useAdmin', async () => {
  const { computed: calculado } = await import('vue');
  return { useAdmin: () => ({ isAdmin: calculado(() => cotacao.admin) }) };
});
vi.mock('dashboard/composables/useBrandedSidebar', () => ({
  useBrandedSidebar: () => ({ brandedColor: ref('') }),
}));
vi.mock('dashboard/composables/useUISettings', () => ({
  useUISettings: () => {
    cotacao.salvar = vi.fn();
    return {
      uiSettings: ref({
        sidebar_width: larguras.salva,
        destaques_no_menu_fechados: cotacao.fechados,
      }),
      updateUISettings: cotacao.salvar,
    };
  },
}));
vi.mock('dashboard/composables/useOnboardingTrail', () => ({
  useOnboardingTrail: () => {
    const passos = ref([]);
    return {
      passos,
      total: computed(() => 0),
      carregar: vi.fn(),
    };
  },
}));
vi.mock('../provider', async () => {
  const { ref: valor } = await import('vue');
  return {
    useSidebarContext: () => {
      larguras.atual = valor(larguras.salva);
      larguras.recolhido = valor(false);
      return {
        isAllowed: to => hasPermissions(META[to.name] || [], estado.chaves),
        resolvePath: to => `/${to.name}`,
        isCollapsed: larguras.recolhido,
        sidebarWidth: larguras.atual,
      };
    },
    usePopoverState: () => ({
      activePopover: valor(null),
      setActivePopover: () => {},
      closeActivePopover: () => {},
      scheduleClose: () => {},
      cancelClose: () => {},
    }),
  };
});

// RouterLink de mentira: `custom` entrega href e navigate ao slot, como o de verdade.
const RouterLink = defineComponent({
  props: { to: { type: Object, required: true }, custom: Boolean },
  setup(props, { slots, attrs }) {
    return () =>
      props.custom
        ? slots.default({ href: `/${props.to.name}`, navigate: () => {} })
        : h('a', { ...attrs, href: `/${props.to.name}` }, slots.default?.());
  },
});

const folha = (name, rotaDaFolha) => ({
  name,
  label: name,
  to: { name: rotaDaFolha },
});
const ITENS = [
  {
    name: 'Conversation',
    label: 'Conversas',
    icon: 'i-lucide-message-circle',
    children: [
      folha('All', 'home'),
      folha('Mentions', 'conversation_mentions'),
    ],
  },
  {
    name: 'CRM',
    label: 'CRM',
    icon: 'i-lucide-kanban-square',
    children: [
      folha('CRM Kanban', 'crm_kanban_index'),
      {
        name: 'CRM Scheduling',
        label: 'Agendamento',
        children: [
          folha('CRM Calendar', 'crm_calendar_index'),
          folha('CRM Booking', 'settings_booking'),
        ],
      },
    ],
  },
  {
    name: 'Reports',
    label: 'Relatórios',
    icon: 'i-lucide-chart-spline',
    children: [
      folha('Report Overview', 'agent_reports_index'),
      folha('Report Conversation', 'conversation_reports'),
    ],
  },
  { ...folha('CentralDeAjuda', 'central_de_ajuda'), icon: 'i-lucide-x' },
  {
    name: 'Settings',
    label: 'Configurações',
    children: [folha('Settings CRM Handoff', 'crm_handoff_settings_index')],
  },
];

const COTACAO = {
  name: 'Insurance',
  label: 'Cotação',
  icon: 'i-lucide-shield-check',
  children: [folha('Insurance Connections', 'autonomia_insurance_connections')],
};
const DESTAQUE = {
  id: 9,
  agente: 'agente_de_cotacao',
  title: 'Cote seguro auto pelo WhatsApp',
  banner_message: 'Cota no Aggilizador. {dias} dias grátis.',
  botao: 'Conhecer',
  dias: 7,
};

const montar = ({
  transicao = false,
  itens = ITENS,
  gavetaAberta = false,
} = {}) => {
  const fechar = vi.fn();
  const gaveta = ref(gavetaAberta);
  const wrapper = mount(
    defineComponent({
      setup: () => () =>
        h('aside', [
          h(ForkSidebarNav, {
            itens,
            onFechar: fechar,
            gavetaAberta: gaveta.value,
          }),
        ]),
    }),
    {
      attachTo: document.body,
      global: {
        components: { RouterLink },
        // Só o bloco de rolagem: a seta some na hora, sem esperar o fim da transição.
        ...(transicao ? { stubs: { transition: true } } : {}),
      },
    }
  );
  return { wrapper, fechar, gaveta };
};

describe('ForkSidebarNav', () => {
  afterEach(() => {
    document.body.innerHTML = '';
    estado.chaves = ['administrator'];
    Object.assign(cotacao, {
      conta: {},
      admin: true,
      config: {},
      fechados: [],
    });
  });

  // #4087: no primeiro acesso, cada área entra quando o Guia monta a parte dela.
  it('nasce aos poucos com o Guia e volta inteiro quando ele termina', async () => {
    const { wrapper } = montar();
    const nomes = () =>
      wrapper
        .findAll('[data-menu-item]')
        .map(item => item.attributes('data-menu-item'));
    const inteiro = nomes();

    mostrarNoMenu(['CRM'], 'CRM');
    await nextTick();
    expect(nomes()).toEqual(['CRM']);

    mostrarNoMenu(null);
    await nextTick();
    expect(nomes()).toEqual(inteiro);
    expect(inteiro.length).toBeGreaterThan(1);
  });

  describe('Cotação (#3719 PR 4)', () => {
    const comOferta = () => {
      cotacao.conta = {
        autonomia_insurance_oferta: true,
        autonomia_insurance_menu: { pilula: 'oferta', dias: 7 },
      };
      cotacao.config = {
        insuranceQuotingEnabled: true,
        menuHighlights: [DESTAQUE],
      };
    };

    it('a pílula acompanha a situação: verde nos dias grátis, âmbar no último dia', () => {
      cotacao.conta = { autonomia_insurance_menu: { pilula: 'ultimo_dia' } };
      const { wrapper } = montar({ itens: [COTACAO] });
      const pilula = wrapper.find('[data-menu-item="Insurance"] [data-pilula]');
      expect(pilula.text()).toBe('FORK_SIDEBAR.COTACAO.ULTIMO_DIA');
      expect(pilula.attributes('data-tom')).toBe('ambar');
    });

    it('sem situação (deu o OK, pagando), sem pílula', () => {
      cotacao.conta = { autonomia_insurance_menu: null };
      const { wrapper } = montar({ itens: [COTACAO] });
      expect(wrapper.find('[data-pilula]').exists()).toBe(false);
    });

    it('o cartão aparece para quem administra a conta com a oferta, com os dias no texto', () => {
      comOferta();
      const { wrapper } = montar({ itens: [COTACAO] });
      const cartao = wrapper.find('[data-destaque-no-menu]');
      expect(cartao.text()).toContain('Cote seguro auto pelo WhatsApp');
      expect(cartao.text()).toContain('Cota no Aggilizador. 7 dias grátis.');
      expect(cartao.find('[data-destaque-botao]').attributes('href')).toBe(
        '/autonomia_insurance'
      );
    });

    // #3912 PR 4: o cartão da Prospecção abre a oferta da Prospecção, mesmo com a Cotação fora do ar.
    it('o cartão da Prospecção leva à oferta da Prospecção', () => {
      cotacao.conta = { autonomia_prospecting_oferta: true };
      cotacao.config = {
        insuranceQuotingEnabled: false,
        menuHighlights: [
          { ...DESTAQUE, id: 10, agente: 'prospeccao', title: 'Ache empresas' },
        ],
      };
      const { wrapper } = montar({ itens: [COTACAO] });
      const cartao = wrapper.find('[data-destaque-no-menu]');
      expect(cartao.text()).toContain('Ache empresas');
      expect(cartao.find('[data-destaque-botao]').attributes('href')).toBe(
        '/autonomia_prospecting_oferta'
      );
    });

    it('fechar o cartão guarda o aviso só para esta pessoa', async () => {
      comOferta();
      const { wrapper } = montar({ itens: [COTACAO] });
      await wrapper.find('[data-fechar-destaque]').trigger('click');
      expect(cotacao.salvar).toHaveBeenCalledWith({
        destaques_no_menu_fechados: [9],
      });
    });

    it('quem não administra, a conta sem a oferta ou o cartão já fechado: sem cartão', () => {
      comOferta();
      cotacao.admin = false;
      expect(
        montar({ itens: [COTACAO] })
          .wrapper.find('[data-destaque-no-menu]')
          .exists()
      ).toBe(false);

      cotacao.admin = true;
      cotacao.fechados = [9];
      expect(
        montar({ itens: [COTACAO] })
          .wrapper.find('[data-destaque-no-menu]')
          .exists()
      ).toBe(false);

      cotacao.fechados = [];
      cotacao.conta = { autonomia_insurance_oferta: false };
      expect(
        montar({ itens: [COTACAO] })
          .wrapper.find('[data-destaque-no-menu]')
          .exists()
      ).toBe(false);
    });
  });

  it('marca só a tela aberta com aria-current e mostra os grupos do layout', () => {
    const { wrapper } = montar();
    const marcados = wrapper.findAll('[aria-current="page"]');
    expect(marcados).toHaveLength(1);
    expect(marcados[0].attributes('data-menu-item')).toBe('CRM');
    expect(wrapper.findAll('h2').map(titulo => titulo.text())).toEqual([
      'FORK_SIDEBAR.GRUPOS.ATENDER',
      'FORK_SIDEBAR.GRUPOS.ACOMPANHAR',
      'FORK_SIDEBAR.GRUPOS.RESULTADOS',
    ]);
  });

  it('gaveta do celular: Esc fecha, e o Tab no último volta ao primeiro', async () => {
    const { fechar, gaveta } = montar();
    gaveta.value = true;
    await nextTick();
    await nextTick();

    const focaveis = [
      ...document.querySelectorAll('aside a[href], aside button'),
    ];
    expect(document.activeElement).toBe(focaveis[0]);
    expect(focaveis[0].hasAttribute('data-fechar-gaveta')).toBe(true);

    focaveis.at(-1).focus();
    document.dispatchEvent(
      new KeyboardEvent('keydown', { key: 'Tab', bubbles: true })
    );
    expect(document.activeElement).toBe(focaveis[0]);

    focaveis[0].focus();
    document.dispatchEvent(
      new KeyboardEvent('keydown', {
        key: 'Tab',
        shiftKey: true,
        bubbles: true,
      })
    );
    expect(document.activeElement).toBe(focaveis.at(-1));

    document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape' }));
    expect(fechar).toHaveBeenCalledTimes(1);
  });

  it('gaveta fechada: Esc não faz nada', () => {
    const { fechar } = montar();
    document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape' }));
    expect(fechar).not.toHaveBeenCalled();
  });

  it('função só com crm_manage_ai continua vendo Configurações no rodapé', () => {
    estado.chaves = ['crm_manage_ai'];
    rota.path = '/central_de_ajuda';
    rota.name = 'central_de_ajuda';
    const { wrapper } = montar();
    const rodape = wrapper.find('[data-menu-rodape]');
    expect(
      rodape
        .findAll('[data-menu-item]')
        .map(item => item.attributes('data-menu-item'))
    ).toEqual(['Settings']);
    rota.path = '/crm_kanban_index';
    rota.name = 'crm_kanban_index';
  });

  it('largura: 256px sem escolha ou com os 200px do upstream; a escolhida pela pessoa fica', () => {
    larguras.salva = 200;
    montar();
    expect(larguras.atual.value).toBe(256);
    larguras.salva = 300;
    montar();
    expect(larguras.atual.value).toBe(300);
    larguras.salva = 240;
  });

  describe('abrir e fechar grupo (#1661: nascem fechados, abrem só no clique)', () => {
    const irPara = async nome => {
      rota.path = `/${nome}`;
      rota.name = nome;
      rota.fullPath = `/${nome}`;
      await nextTick();
      await nextTick();
    };
    const botao = (wrapper, nome) =>
      wrapper.find(`button[data-menu-item="${nome}"]`);
    const aberto = (wrapper, nome) =>
      botao(wrapper, nome).attributes('aria-expanded');

    afterEach(async () => {
      await irPara('crm_kanban_index');
    });

    it('(a)(e) o grupo da tela atual nasce FECHADO e realçado; clicar abre e clicar de novo fecha (#1661)', async () => {
      await irPara('home');
      const { wrapper } = montar();
      await nextTick();
      expect(aberto(wrapper, 'Conversation')).toBe('false');
      expect(botao(wrapper, 'Conversation').classes()).toContain(
        'bg-n-blue-3/70'
      );
      await botao(wrapper, 'Conversation').trigger('click');
      expect(aberto(wrapper, 'Conversation')).toBe('true');
      await botao(wrapper, 'Conversation').trigger('click');
      expect(aberto(wrapper, 'Conversation')).toBe('false');
    });

    it('(b) navegar para outra tela do mesmo grupo não abre sozinho', async () => {
      await irPara('home');
      const { wrapper } = montar();
      await nextTick();
      await irPara('conversation_mentions');
      expect(aberto(wrapper, 'Conversation')).toBe('false');
    });

    it('(c) um aberto por vez: abrir outro grupo fecha o anterior', async () => {
      await irPara('home');
      const { wrapper } = montar();
      await nextTick();
      await botao(wrapper, 'Conversation').trigger('click');
      await botao(wrapper, 'Reports').trigger('click');
      expect(aberto(wrapper, 'Reports')).toBe('true');
      expect(aberto(wrapper, 'Conversation')).toBe('false');
    });

    it('(d) Agenda continua fechada na tela filha até o clique', async () => {
      await irPara('crm_calendar_index');
      const { wrapper } = montar();
      await nextTick();
      expect(aberto(wrapper, 'Agenda')).toBe('false');
      await botao(wrapper, 'Agenda').trigger('click');
      expect(aberto(wrapper, 'Agenda')).toBe('true');
    });
  });
});

// #1781: o menu não rola sozinho na troca de tela, e a borda avisa quando há itens fora da área visível.
const scrollIntoViewOriginal = Element.prototype.scrollIntoView;

describe('ForkSidebarNav: rolagem (#1781)', () => {
  afterEach(() => {
    document.body.innerHTML = '';
    Element.prototype.scrollIntoView = scrollIntoViewOriginal;
  });

  const medidas = (el, { topo, altura = 400, total = 1000 }) => {
    Object.defineProperty(el, 'clientHeight', {
      value: altura,
      configurable: true,
    });
    Object.defineProperty(el, 'scrollHeight', {
      value: total,
      configurable: true,
    });
    el.scrollTop = topo;
    el.dispatchEvent(new Event('scroll'));
  };

  it('trocar de tela não rola o menu', async () => {
    const rolar = vi.fn();
    Element.prototype.scrollIntoView = rolar;
    montar();
    rota.name = 'crm_calendar_index';
    rota.fullPath = '/crm_calendar_index';
    await nextTick();
    await nextTick();
    expect(rolar).not.toHaveBeenCalled();
    rota.name = 'crm_kanban_index';
    rota.fullPath = '/crm_kanban_index';
  });

  describe('abrir a gaveta com a pílula da Cotação (#3719 PR 4)', () => {
    const rectOriginal = Element.prototype.getBoundingClientRect;
    const matchMediaOriginal = window.matchMedia;

    beforeEach(() => {
      vi.useFakeTimers({ toFake: ['setTimeout', 'clearTimeout'] });
      // A lista mostra 400 px a partir do topo; o item da Cotação está 600 px abaixo do topo dela.
      Element.prototype.getBoundingClientRect = function rect() {
        if (this.tagName === 'NAV') return { top: 0, height: 400 };
        if (this.tagName === 'LI') return { top: 600, height: 40 };
        return { top: 0, height: 0 };
      };
    });

    afterEach(() => {
      window.matchMedia = matchMediaOriginal;
      vi.useRealTimers();
      Element.prototype.getBoundingClientRect = rectOriginal;
      window.localStorage.clear();
      cotacao.conta = {};
    });

    // A gaveta terminou de deslizar: o `transitionend` do `transform` do <aside>.
    const deslizou = wrapper => {
      const aside = wrapper.find('aside').element;
      const evento = new Event('transitionend');
      evento.propertyName = 'transform';
      aside.dispatchEvent(evento);
    };

    // Abre a gaveta com a lista no topo e devolve onde ela parou.
    const abrir = async ({ gaveta, wrapper }) => {
      const nav = wrapper.find('nav').element;
      nav.scrollTop = 0;
      gaveta.value = true;
      await nextTick();
      deslizou(wrapper);
      const topo = nav.scrollTop;
      gaveta.value = false;
      await nextTick();
      return topo;
    };

    it('âmbar: o item fica no centro da lista toda vez que a gaveta abre', async () => {
      cotacao.conta = { autonomia_insurance_menu: { pilula: 'pausa' } };
      const menu = montar({ itens: [COTACAO] });
      // 600 - 0 - (400 - 40) / 2
      expect(await abrir(menu)).toBe(420);
      expect(await abrir(menu)).toBe(420);
    });

    it('verde: uma vez por situação neste aparelho (a oferta não esconde os dias grátis)', async () => {
      cotacao.conta = {
        autonomia_insurance_menu: { pilula: 'oferta', dias: 7 },
      };
      const oferta = montar({ itens: [COTACAO] });
      expect(await abrir(oferta)).toBe(420);
      expect(await abrir(oferta)).toBe(0);
      oferta.wrapper.unmount();

      cotacao.conta = {
        autonomia_insurance_menu: { pilula: 'gratis', dias: 4 },
      };
      const gratis = montar({ itens: [COTACAO] });
      expect(await abrir(gratis)).toBe(420);
      expect(await abrir(gratis)).toBe(0);
    });

    it('a situação que chega com a gaveta já aberta também rola', async () => {
      cotacao.conta = {};
      const { gaveta, wrapper } = montar({ itens: [COTACAO] });
      const nav = wrapper.find('nav').element;
      gaveta.value = true;
      await nextTick();
      deslizou(wrapper);
      expect(nav.scrollTop).toBe(0);
      cotacao.conta = { autonomia_insurance_menu: { pilula: 'ultimo_dia' } };
      cotacao.versao.value += 1;
      await nextTick();
      await nextTick();
      expect(nav.scrollTop).toBe(420);
    });

    it('o menu que monta com a gaveta já aberta (as funções da conta chegaram depois) também rola', async () => {
      cotacao.conta = { autonomia_insurance_menu: { pilula: 'pausa' } };
      const { gaveta, wrapper } = montar({
        itens: [COTACAO],
        gavetaAberta: true,
      });
      await nextTick();
      await nextTick();
      expect(gaveta.value).toBe(true);
      expect(wrapper.find('nav').element.scrollTop).toBe(420);
    });

    it('montado com a gaveta já aberta: foco no primeiro, Tab dá a volta, Esc fecha e a lista rola até a Cotação', async () => {
      cotacao.conta = { autonomia_insurance_menu: { pilula: 'pausa' } };
      const { fechar, wrapper } = montar({
        itens: [COTACAO],
        gavetaAberta: true,
      });
      await nextTick();
      await nextTick();
      deslizou(wrapper);
      expect(wrapper.find('nav').element.scrollTop).toBe(420);

      const focaveis = [
        ...document.querySelectorAll('aside a[href], aside button'),
      ];
      expect(document.activeElement).toBe(focaveis[0]);
      focaveis.at(-1).focus();
      document.dispatchEvent(
        new KeyboardEvent('keydown', { key: 'Tab', bubbles: true })
      );
      expect(document.activeElement).toBe(focaveis[0]);
      document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape' }));
      expect(fechar).toHaveBeenCalledTimes(1);
    });

    it('montado sem gaveta aberta (computador, ou celular com ela fechada) não rola nem grava a marca', async () => {
      cotacao.conta = {
        autonomia_insurance_menu: { pilula: 'gratis', dias: 4 },
      };
      const verde = montar({ itens: [COTACAO] });
      await nextTick();
      deslizou(verde.wrapper);
      vi.advanceTimersByTime(1000);
      expect(verde.wrapper.find('nav').element.scrollTop).toBe(0);
      expect(
        window.localStorage.getItem('autonomia:menu:cotacao-verde-vista')
      ).toBeNull();
      verde.wrapper.unmount();

      // A situação que muda com o menu aberto no computador também não rola.
      cotacao.conta = { autonomia_insurance_menu: { pilula: 'pausa' } };
      const ambar = montar({ itens: [COTACAO] });
      cotacao.conta = { autonomia_insurance_menu: { pilula: 'ultimo_dia' } };
      cotacao.versao.value += 1;
      await nextTick();
      await nextTick();
      vi.advanceTimersByTime(1000);
      expect(ambar.wrapper.find('nav').element.scrollTop).toBe(0);
    });

    it('não rola antes de a gaveta parar de deslizar; sem o transitionend, a reserva rola', async () => {
      cotacao.conta = { autonomia_insurance_menu: { pilula: 'pausa' } };
      const { gaveta, wrapper } = montar({ itens: [COTACAO] });
      const nav = wrapper.find('nav').element;
      gaveta.value = true;
      await nextTick();
      vi.advanceTimersByTime(300);
      expect(nav.scrollTop).toBe(0);
      vi.advanceTimersByTime(300);
      expect(nav.scrollTop).toBe(420);
    });

    it('com a animação reduzida, rola sem esperar o deslize', async () => {
      window.matchMedia = consulta => ({
        matches: consulta.includes('prefers-reduced-motion'),
        addEventListener: () => {},
        removeEventListener: () => {},
        addListener: () => {},
        removeListener: () => {},
      });
      cotacao.conta = { autonomia_insurance_menu: { pilula: 'pausa' } };
      const { gaveta, wrapper } = montar({ itens: [COTACAO] });
      gaveta.value = true;
      await nextTick();
      await nextTick();
      expect(wrapper.find('nav').element.scrollTop).toBe(420);
    });
  });

  it('setas e esmaecido aparecem e somem conforme a rolagem; clicar rola uma tela', async () => {
    const { wrapper } = montar({ transicao: true });
    const nav = wrapper.find('nav').element;
    nav.scrollBy = vi.fn();
    const ver = seletor => wrapper.find(seletor).exists();

    medidas(nav, { topo: 0, total: 400 });
    await nextTick();
    expect(ver('[data-seta="acima"]')).toBe(false);
    expect(ver('[data-seta="abaixo"]')).toBe(false);

    medidas(nav, { topo: 0 });
    await nextTick();
    expect(ver('[data-seta="acima"]')).toBe(false);
    expect(ver('[data-seta="abaixo"]')).toBe(true);
    expect(ver('[data-esmaecido-baixo]')).toBe(true);
    const baixo = wrapper.find('[data-seta="abaixo"]');
    expect(baixo.attributes('aria-label')).toBe('FORK_SIDEBAR.ROLAR_ABAIXO');
    expect(baixo.classes()).toContain('size-11');
    expect(baixo.text()).toBe('');
    const esmaecido = wrapper.find('[data-esmaecido-baixo]');
    expect(esmaecido.attributes('aria-hidden')).toBe('true');
    expect(esmaecido.classes()).toContain('pointer-events-none');

    await baixo.trigger('click');
    expect(nav.scrollBy).toHaveBeenCalledWith({ top: 352, behavior: 'smooth' });

    medidas(nav, { topo: 300 });
    await nextTick();
    expect(ver('[data-seta="acima"]')).toBe(true);
    expect(ver('[data-seta="abaixo"]')).toBe(true);

    medidas(nav, { topo: 600 });
    await nextTick();
    expect(ver('[data-seta="acima"]')).toBe(true);
    expect(ver('[data-seta="abaixo"]')).toBe(false);
    expect(wrapper.find('[data-seta="acima"]').attributes('aria-label')).toBe(
      'FORK_SIDEBAR.ROLAR_ACIMA'
    );
    await wrapper.find('[data-seta="acima"]').trigger('click');
    expect(nav.scrollBy).toHaveBeenLastCalledWith({
      top: -352,
      behavior: 'smooth',
    });
  });
  it('seta focada que some: o foco vai para a do outro lado ou, sem nenhuma, para a lista', async () => {
    const { wrapper } = montar({ transicao: true });
    const nav = wrapper.find('nav').element;
    const seta = lado => document.querySelector(`[data-seta="${lado}"]`);
    await nextTick();

    medidas(nav, { topo: 300 });
    await nextTick();
    seta('abaixo').focus();
    medidas(nav, { topo: 600 });
    await nextTick();
    await nextTick();
    expect(document.activeElement).toBe(seta('acima'));

    medidas(nav, { topo: 0, total: 400 });
    await nextTick();
    await nextTick();
    expect(document.activeElement).toBe(nav);
  });

  // #4067: com o Teleport `defer`, um redesenho do menu na mesma rodada da montagem (a página ao lado mudando um dado
  // que o menu lê) deixava o botão preso no pé, invisível, e abria um buraco entre Configurações e o Guia.
  it('o Recolher vai para o topo mesmo quando o menu se redesenha durante a montagem', async () => {
    const pronto = ref(false);
    const itens = ref(ITENS);
    const topo = ref(null);
    const Pagina = defineComponent({
      setup() {
        itens.value = [...ITENS];
        return () => h('main');
      },
    });
    const wrapper = mount(
      defineComponent({
        setup: () => () =>
          pronto.value
            ? h('div', [
                h('aside', [
                  h('div', { ref: topo, 'data-topo': '' }),
                  h(ForkSidebarNav, {
                    itens: itens.value,
                    alvoDoRecolher: topo.value,
                  }),
                ]),
                h(Pagina),
              ])
            : null,
      }),
      { attachTo: document.body, global: { components: { RouterLink } } }
    );
    pronto.value = true;
    await nextTick();
    await nextTick();
    expect(wrapper.find('[data-topo] [data-recolher-menu]').exists()).toBe(
      true
    );
    expect(wrapper.find('[data-menu-novo] [data-recolher-menu]').exists()).toBe(
      false
    );
  });

  it('recolher com o foco num item devolve o foco ao ícone equivalente no trilho', async () => {
    const { wrapper } = montar();
    wrapper.find('button[data-menu-item="Conversation"]').element.focus();
    larguras.recolhido.value = true;
    await nextTick();
    await nextTick();
    expect(document.activeElement.getAttribute('data-menu-item')).toBe(
      'Conversation'
    );
    expect(wrapper.find('button[data-menu-item="Conversation"]').exists()).toBe(
      false
    );
  });
});
