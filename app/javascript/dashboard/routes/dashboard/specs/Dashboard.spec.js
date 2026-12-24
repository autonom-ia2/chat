import { computed, h, nextTick, onMounted, onUnmounted, ref } from 'vue';
import { createMemoryHistory, createRouter } from 'vue-router';
import { flushPromises, mount } from '@vue/test-utils';
import { useTelaDeConversa } from 'dashboard/components-next/sidebar/useTelaDeConversa';
import { useCallsStore } from 'dashboard/stores/calls';
import { useLigacoesWahaStore } from 'dashboard/stores/ligacoesWaha';
import { useTemVoz } from 'dashboard/components/autonomia/guide/voz/useTemVoz';
import Dashboard from '../Dashboard.vue';

const uiSettingsState = vi.hoisted(() => ({ current: {} }));

vi.mock('dashboard/composables/useUISettings', async () => {
  const { computed: createComputed } = await import('vue');
  return {
    useUISettings: () => ({
      uiSettings: createComputed(() => uiSettingsState.current),
      updateUISettings: vi.fn(),
    }),
  };
});

vi.mock('dashboard/composables/useAccount', async () => {
  const { ref: createRef } = await import('vue');
  return { useAccount: () => ({ accountId: createRef(1) }) };
});

vi.mock('dashboard/composables/useFusoAutomatico', () => ({
  useFusoAutomatico: vi.fn(),
}));

// #2477: a tela de conversa não tem o botão flutuante do menu.
vi.mock('dashboard/components-next/sidebar/useTelaDeConversa', async () => {
  const { ref: createRef } = await import('vue');
  const telaDeConversa = createRef(false);
  return { useTelaDeConversa: () => telaDeConversa };
});
const telaDeConversa = useTelaDeConversa();

// O que o Guia muda tem spec própria (useTelaEmDia.spec.js).
vi.mock('dashboard/components/autonomia/guide/useTelaEmDia', () => ({
  useTelaEmDia: () => ({ versaoDaTela: 0 }),
}));

// #4086: a conversa por voz com o Guia, desligada na conta até alguém ligar.
vi.mock('dashboard/components/autonomia/guide/voz/useTemVoz', async () => {
  const { ref: createRef } = await import('vue');
  const temVoz = createRef(false);
  return { useTemVoz: () => temVoz };
});
const temVoz = useTemVoz();

vi.mock('dashboard/composables/useRingingCallsOnLoad', () => ({
  useRingingCallsOnLoad: vi.fn(),
}));

vi.mock('dashboard/stores/calls', async () => {
  const { reactive } = await import('vue');
  const calls = reactive({ hasActiveCall: false, hasIncomingCall: false });
  return { useCallsStore: () => calls };
});
const calls = useCallsStore();

vi.mock('dashboard/stores/ligacoesWaha', async () => {
  const { reactive } = await import('vue');
  const ligacoesWaha = reactive({ ligacoes: [] });
  return { useLigacoesWahaStore: () => ligacoesWaha };
});
const ligacoesWaha = useLigacoesWahaStore();

const RoutedContent = { template: '<div class="routed-content" />' };

const ROUTES = [
  { path: '/', name: 'home', component: RoutedContent },
  {
    path: '/billing',
    name: 'billing_settings_index',
    component: RoutedContent,
  },
];

const createUpgradePageStub = paywalled => ({
  name: 'UpgradePage',
  props: { bypassUpgradePage: { type: Boolean, default: false } },
  setup(props, { expose, slots }) {
    expose({
      isAccountPaywalled: computed(() => paywalled.value),
      shouldShowUpgradePage: computed(
        () => !props.bypassUpgradePage && paywalled.value
      ),
    });
    return () => h('div', { class: 'upgrade-page' }, slots.default?.());
  },
});

// ninja-keys binds cmd+k / ctrl+k when it connects and unbinds when it
// disconnects, so the hotkey only works while the component stays mounted.
const createCommandBarStub = (tracker, name = 'CommandBar') => ({
  name,
  props: { isPaywalled: { type: Boolean, default: false } },
  setup(props) {
    tracker.mounts += 1;
    const onKeydown = event => {
      if (event.key === 'k' && (event.metaKey || event.ctrlKey)) {
        tracker.opens += 1;
      }
    };
    onMounted(() => document.addEventListener('keydown', onKeydown));
    onUnmounted(() => document.removeEventListener('keydown', onKeydown));
    return () =>
      h('div', {
        class: ['command-bar', name],
        'data-paywalled': String(props.isPaywalled),
      });
  },
});

const pressHotkey = (modifier = 'metaKey') =>
  document.dispatchEvent(
    new KeyboardEvent('keydown', { key: 'k', [modifier]: true })
  );

describe('Dashboard', () => {
  let wrapper;

  const mountDashboard = async ({
    paywalled = false,
    routeName = 'home',
    commandBarV2 = false,
  } = {}) => {
    uiSettingsState.current = { command_bar_v2: commandBarV2 };
    const isPaywalled = ref(paywalled);
    const commandBar = { mounts: 0, opens: 0 };
    const router = createRouter({
      history: createMemoryHistory(),
      routes: ROUTES,
    });
    await router.push({ name: routeName });
    await router.isReady();

    wrapper = mount(Dashboard, {
      global: {
        plugins: [router],
        stubs: {
          UpgradePage: createUpgradePageStub(isPaywalled),
          CommandBar: createCommandBarStub(commandBar),
          CommandBarV2: createCommandBarStub(commandBar, 'CommandBarV2'),
          NextSidebar: true,
          MobileSidebarLauncher: true,
          CopilotLauncher: true,
          CopilotContainer: true,
          LigacaoNaFrente: true,
          PlayerDaEscuta: true,
          AddAccountModal: true,
          WootKeyShortcutModal: true,
          // Fork-only children that read the Vuex store; the spec mounts
          // without one, so they are stubbed like the upstream launchers.
          AutonomiaGuideLauncher: true,
          AutonomiaCopilotContainer: true,
          GuiaNaTela: true,
          VozNaTela: true,
          CrmFollowUpReminderModal: true,
          EmailCampaignAiToast: true,
        },
      },
    });
    await flushPromises();

    return { wrapper, router, isPaywalled, commandBar };
  };

  const isCommandBarPaywalled = () =>
    wrapper.find('.command-bar').attributes('data-paywalled') === 'true';

  afterEach(() => {
    wrapper?.unmount();
    telaDeConversa.value = false;
    temVoz.value = false;
    calls.hasIncomingCall = false;
    ligacoesWaha.ligacoes = [];
    window.innerWidth = 1024;
  });

  // #4086: a barra fica embaixo da página inteira, fora do que se prende a ela.
  it('a barra da voz só existe com o recurso ligado, embaixo da página', async () => {
    await mountDashboard();
    expect(wrapper.find('voz-na-tela-stub').exists()).toBe(false);

    temVoz.value = true;
    await nextTick();
    const barra = wrapper.find('voz-na-tela-stub');
    expect(barra.element.parentElement).toBe(wrapper.element);
    expect(barra.element.closest('[data-pagina]')).toBeNull();
  });

  // #2477: abaixo de md, o layout reserva embaixo a faixa do botão flutuante
  // do menu, para nenhuma tela ficar com botão por baixo dele.
  describe('mobile menu launcher strip', () => {
    it('reserves the strip below md outside the conversation screen', async () => {
      await mountDashboard();

      expect(wrapper.find('main').classes()).toContain('max-md:pb-20');
    });

    it('does not reserve it on the conversation screen, which has no launcher', async () => {
      telaDeConversa.value = true;
      await mountDashboard();

      expect(wrapper.find('main').classes()).not.toContain('max-md:pb-20');
    });
  });

  // #3856: com a gaveta do menu aberta no celular, o Sidebar.vue deixa `inert` a camada da página. A ligação, o
  // lembrete e as janelas que a gaveta abre ficam fora dela, para atender ao toque com o menu aberto.
  describe('fundo da gaveta do menu', () => {
    it('a página e o botão do menu ficam na camada que fica inert', async () => {
      await mountDashboard();
      const fundo = wrapper.find('main > [data-fundo-da-gaveta]');

      expect(fundo.classes()).toContain('contents');
      expect(fundo.find('.routed-content').exists()).toBe(true);
      expect(fundo.find('.upgrade-page').exists()).toBe(true);
      expect(fundo.find('mobile-sidebar-launcher-stub').exists()).toBe(true);
    });

    it('ligação, lembrete e janelas ficam fora dela', async () => {
      await mountDashboard();
      const fundo = wrapper.find('[data-fundo-da-gaveta]');

      [
        'ligacao-na-frente-stub',
        'crm-follow-up-reminder-modal-stub',
        'add-account-modal-stub',
        'woot-key-shortcut-modal-stub',
        '.command-bar',
      ].forEach(seletor => {
        expect(wrapper.find(seletor).exists()).toBe(true);
        expect(fundo.find(seletor).exists()).toBe(false);
      });
    });
  });

  // #4084: com o Guia na tela, a página é uma camada só (`contain`), e uma gaveta presa ao `body` cobriria o que flutua
  // dentro dela: a ligação tocaria sem ninguém achar o "Atender".
  it('ligação, escuta, lembrete e a busca ficam fora da página', async () => {
    calls.hasIncomingCall = true;
    await mountDashboard();
    const pagina = wrapper.find('[data-pagina]');

    expect(pagina.find('.routed-content').exists()).toBe(true);
    [
      'ligacao-na-frente-stub',
      'player-da-escuta-stub',
      'crm-follow-up-reminder-modal-stub',
      '.command-bar',
    ].forEach(seletor => {
      expect(wrapper.find(seletor).exists()).toBe(true);
      expect(pagina.find(seletor).exists()).toBe(false);
    });
  });

  // #3856: a gaveta do menu fecha sozinha quando a tela alarga e quando chega ligação: o cartão da ligação fica fora
  // da gaveta e precisa atender ao toque e ao leitor de tela, que o aria-modal da gaveta esconderia.
  describe('gaveta do menu fecha sozinha', () => {
    const gavetaAberta = () => wrapper.vm.isMobileSidebarOpen;

    it('alargar a tela fecha a gaveta: voltar ao celular não a reabre sozinha', async () => {
      window.innerWidth = 390;
      await mountDashboard();
      wrapper.vm.toggleMobileSidebar();
      await nextTick();
      expect(gavetaAberta()).toBe(true);

      window.innerWidth = 1024;
      window.dispatchEvent(new Event('resize'));
      await nextTick();
      expect(gavetaAberta()).toBe(false);
    });

    it('a ligação do canal fecha a gaveta', async () => {
      await mountDashboard();
      wrapper.vm.toggleMobileSidebar();
      await nextTick();
      expect(gavetaAberta()).toBe(true);

      calls.hasIncomingCall = true;
      await nextTick();
      expect(gavetaAberta()).toBe(false);
    });

    it('a ligação do WhatsApp fecha a gaveta; uma que termina, não', async () => {
      ligacoesWaha.ligacoes = [{ id: 1 }];
      await mountDashboard();
      wrapper.vm.toggleMobileSidebar();
      await nextTick();

      ligacoesWaha.ligacoes = [];
      await nextTick();
      expect(gavetaAberta()).toBe(true);

      ligacoesWaha.ligacoes = [{ id: 2 }];
      await nextTick();
      expect(gavetaAberta()).toBe(false);
    });

    it('uma ligação do WhatsApp que termina enquanto outra chega também fecha a gaveta', async () => {
      ligacoesWaha.ligacoes = [{ id: 1 }];
      await mountDashboard();
      wrapper.vm.toggleMobileSidebar();
      await nextTick();

      ligacoesWaha.ligacoes = [{ id: 2 }];
      await nextTick();
      expect(gavetaAberta()).toBe(false);
    });
  });

  describe('when the account is not paywalled', () => {
    it('renders the routed content and keeps the upgrade page hidden', async () => {
      await mountDashboard();

      expect(wrapper.find('.routed-content').exists()).toBe(true);
      expect(wrapper.find('.upgrade-page').isVisible()).toBe(false);
    });

    it('mounts the command bar', async () => {
      const { commandBar } = await mountDashboard();

      expect(wrapper.find('.command-bar').exists()).toBe(true);
      expect(commandBar.mounts).toBe(1);
    });

    it('mounts ninja-keys until the user enables the v2 command bar', async () => {
      await mountDashboard();

      expect(wrapper.find('.command-bar.CommandBar').exists()).toBe(true);
      expect(wrapper.find('.command-bar.CommandBarV2').exists()).toBe(false);
    });

    // Fork (upgrade 4.20.1, #3120): the v2 command bar (jumpbar) stays off;
    // ⌘K focuses the conversation list search (#2211).
    it('keeps ninja-keys even when the user setting asks for the v2 command bar', async () => {
      const { commandBar } = await mountDashboard({ commandBarV2: true });

      expect(wrapper.find('.command-bar.CommandBar').exists()).toBe(true);
      expect(wrapper.find('.command-bar.CommandBarV2').exists()).toBe(false);
      expect(commandBar.mounts).toBe(1);
    });

    it('marks the command bar as not paywalled', async () => {
      await mountDashboard();

      expect(isCommandBarPaywalled()).toBe(false);
    });
  });

  describe('when the account is paywalled', () => {
    it('replaces the routed content with the upgrade page', async () => {
      await mountDashboard({ paywalled: true });

      expect(wrapper.find('.routed-content').exists()).toBe(false);
      expect(wrapper.find('.upgrade-page').isVisible()).toBe(true);
    });

    it('keeps the command bar mounted', async () => {
      const { commandBar } = await mountDashboard({ paywalled: true });

      expect(wrapper.find('.command-bar').exists()).toBe(true);
      expect(commandBar.mounts).toBe(1);
    });

    it('marks the command bar as paywalled', async () => {
      await mountDashboard({ paywalled: true });

      expect(isCommandBarPaywalled()).toBe(true);
    });

    it.each(['metaKey', 'ctrlKey'])('opens on %s + k', async modifier => {
      const { commandBar } = await mountDashboard({ paywalled: true });

      pressHotkey(modifier);

      expect(commandBar.opens).toBe(1);
    });
  });

  describe('across the paywall transition', () => {
    it('does not remount the command bar when the upgrade page takes over', async () => {
      const { isPaywalled, commandBar } = await mountDashboard();

      isPaywalled.value = true;
      await nextTick();

      expect(wrapper.find('.routed-content').exists()).toBe(false);
      expect(wrapper.find('.command-bar').exists()).toBe(true);
      expect(commandBar.mounts).toBe(1);
      expect(isCommandBarPaywalled()).toBe(true);
    });

    it('keeps handling the hotkey after the upgrade page takes over', async () => {
      const { isPaywalled, commandBar } = await mountDashboard();

      pressHotkey();
      isPaywalled.value = true;
      await nextTick();
      pressHotkey();

      expect(commandBar.opens).toBe(2);
    });

    it('restores the routed content when the paywall clears', async () => {
      const { isPaywalled, commandBar } = await mountDashboard({
        paywalled: true,
      });

      isPaywalled.value = false;
      await nextTick();

      expect(wrapper.find('.routed-content').exists()).toBe(true);
      expect(wrapper.find('.command-bar').exists()).toBe(true);
      expect(commandBar.mounts).toBe(1);
      expect(isCommandBarPaywalled()).toBe(false);
    });
  });

  describe('on a route that bypasses the upgrade page', () => {
    it('keeps the routed content while the account is paywalled', async () => {
      await mountDashboard({
        paywalled: true,
        routeName: 'billing_settings_index',
      });

      expect(wrapper.find('.routed-content').exists()).toBe(true);
      expect(wrapper.find('.upgrade-page').isVisible()).toBe(false);
    });

    it('still marks the command bar as paywalled', async () => {
      await mountDashboard({
        paywalled: true,
        routeName: 'billing_settings_index',
      });

      expect(isCommandBarPaywalled()).toBe(true);
    });

    it('keeps one command bar when navigating away from the upgrade page', async () => {
      const { router, commandBar } = await mountDashboard({ paywalled: true });

      await router.push({ name: 'billing_settings_index' });
      await flushPromises();

      expect(wrapper.find('.routed-content').exists()).toBe(true);
      expect(commandBar.mounts).toBe(1);
      expect(isCommandBarPaywalled()).toBe(true);
    });
  });
});
