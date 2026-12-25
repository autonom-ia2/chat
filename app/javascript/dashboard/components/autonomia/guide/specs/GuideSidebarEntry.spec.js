import { nextTick, ref } from 'vue';
import { mount } from '@vue/test-utils';
import { useTelaComGuia } from '../telaComGuia';
import GuideSidebarEntry from '../GuideSidebarEntry.vue';

const disponivel = ref(true);
const uiSettingsRef = ref({});
const updateUISettings = vi.fn(patch => {
  uiSettingsRef.value = { ...uiSettingsRef.value, ...patch };
});
vi.mock('dashboard/composables/useUISettings', () => ({
  useUISettings: () => ({ uiSettings: uiSettingsRef, updateUISettings }),
}));
const painelAberto = ref(false);
const abrir = vi.fn(preferencias => {
  painelAberto.value = true;
  uiSettingsRef.value = { ...uiSettingsRef.value, ...preferencias };
});
const fechar = vi.fn(() => {
  painelAberto.value = false;
});
vi.mock('dashboard/composables/usePainelDoGuia', () => ({
  usePainelDoGuia: () => ({ aberto: painelAberto, abrir, fechar }),
}));
vi.mock('dashboard/composables/store', () => ({
  useMapGetter: getter => {
    if (getter === 'accounts/getAccount') {
      return ref(() => ({ autonomia_guide_available: disponivel.value }));
    }
    if (getter === 'accounts/isRTL') return ref(false);
    return ref(1);
  },
}));
// #859 — a rota aberta: tela com o Guia embutido esconde esta entrada.
const rotaAtual = { meta: {} };
vi.mock('vue-router', () => ({ useRoute: () => rotaAtual }));
const corDaMarca = ref('');
vi.mock('dashboard/composables/useBrandedSidebar', () => ({
  useBrandedSidebar: () => ({ brandedColor: corDaMarca }),
}));

// O balão vai para o <body> (Teleport); nos testes de comportamento ele fica no lugar,
// para o wrapper achá-lo. O teste do Teleport de verdade monta sem esse stub.
const montar = (props = {}) =>
  mount(GuideSidebarEntry, {
    props,
    global: { mocks: { $t: key => key }, stubs: { teleport: true } },
  });
const intro = w => w.find('[data-guia-intro]');
const ponto = w => w.find('[data-guia-ponto]');

// #697 — entrada do Guia no pé da barra lateral (computador).
// Uma tela com o Guia dentro dela, como os Primeiros passos.
const telaComOGuia = () =>
  mount({
    setup() {
      useTelaComGuia();
      return () => null;
    },
  });

describe('GuideSidebarEntry', () => {
  beforeEach(() => {
    disponivel.value = true;
    rotaAtual.meta = {};
    uiSettingsRef.value = {};
    painelAberto.value = false;
    window.sessionStorage.clear();
  });

  afterEach(() => {
    vi.clearAllMocks();
  });

  it('não aparece quando a conta não tem o Guia', () => {
    disponivel.value = false;
    const wrapper = montar();
    expect(wrapper.find('[data-guia-abrir]').exists()).toBe(false);
    wrapper.unmount();
  });

  it('some na tela que já traz a conversa do Guia embutida', () => {
    rotaAtual.meta = { guiaEmbutido: true };
    const wrapper = montar();
    expect(wrapper.find('[data-guia-abrir]').exists()).toBe(false);
    expect(intro(wrapper).exists()).toBe(false);
    wrapper.unmount();
  });

  it('some enquanto uma tela com o Guia está montada, e volta quando ela sai', async () => {
    const wrapper = montar();
    const entrada = () => wrapper.find('[data-guia-abrir]').exists();
    expect(entrada()).toBe(true);

    const primeira = telaComOGuia();
    await nextTick();
    expect(entrada()).toBe(false);

    // A tela nova entra antes de a antiga sair.
    const segunda = telaComOGuia();
    primeira.unmount();
    await nextTick();
    expect(entrada()).toBe(false);

    segunda.unmount();
    await nextTick();
    expect(entrada()).toBe(true);
    wrapper.unmount();
  });

  it('mostra o rótulo com a barra aberta e só o ícone com ela recolhida', () => {
    const aberta = montar();
    expect(aberta.text()).toContain('AUTONOMIA_GUIDE.LAUNCHER_LABEL');
    aberta.unmount();

    const recolhida = montar({ isCollapsed: true });
    const botao = recolhida.get('[data-guia-abrir]');
    expect(botao.text()).not.toContain('AUTONOMIA_GUIDE.LAUNCHER_LABEL');
    expect(botao.attributes('aria-label')).toBe(
      'AUTONOMIA_GUIDE.LAUNCHER_LABEL'
    );
    recolhida.unmount();
  });

  it('na primeira vez mostra o balão e o ponto', () => {
    const wrapper = montar();
    expect(intro(wrapper).exists()).toBe(true);
    expect(ponto(wrapper).exists()).toBe(true);
    wrapper.unmount();
  });

  it('Entendi grava que viu e some; o ponto fica até abrir o Guia', async () => {
    const wrapper = montar();
    await wrapper.get('[data-guia-entendi]').trigger('click');
    expect(updateUISettings).toHaveBeenCalledWith({
      autonomia_guide_intro_seen: true,
    });
    expect(intro(wrapper).exists()).toBe(false);
    expect(ponto(wrapper).exists()).toBe(true);
    wrapper.unmount();
  });

  it('Depois esconde nesta sessão sem gravar nada', async () => {
    const wrapper = montar();
    await wrapper.get('[data-guia-depois]').trigger('click');
    expect(updateUISettings).not.toHaveBeenCalled();
    expect(intro(wrapper).exists()).toBe(false);
    wrapper.unmount();
    const deNovo = montar();
    expect(intro(deNovo).exists()).toBe(false);
    deNovo.unmount();
  });

  it('abrir o Guia apaga balão e ponto de vez e fecha os outros painéis', async () => {
    const wrapper = montar();
    await wrapper.get('[data-guia-abrir]').trigger('click');
    expect(abrir).toHaveBeenCalledWith({
      autonomia_guide_intro_seen: true,
      autonomia_guide_opened: true,
    });
    await nextTick();
    expect(intro(wrapper).exists()).toBe(false);
    expect(ponto(wrapper).exists()).toBe(false);
    expect(wrapper.get('[data-guia-abrir]').attributes('aria-expanded')).toBe(
      'true'
    );
    wrapper.unmount();
  });

  it('com o Guia aberto, clicar de novo fecha sem regravar as marcas', async () => {
    painelAberto.value = true;
    uiSettingsRef.value = {
      autonomia_guide_intro_seen: true,
      autonomia_guide_opened: true,
    };
    const wrapper = montar();
    await wrapper.get('[data-guia-abrir]').trigger('click');
    expect(fechar).toHaveBeenCalledTimes(1);
    expect(updateUISettings).not.toHaveBeenCalled();
    wrapper.unmount();
  });

  it('quando o painel fecha por fora, o foco volta para o botão', async () => {
    painelAberto.value = true;
    uiSettingsRef.value = { autonomia_guide_opened: true };
    const alvo = document.createElement('div');
    document.body.appendChild(alvo);
    const conectado = mount(GuideSidebarEntry, {
      attachTo: alvo,
      global: { mocks: { $t: key => key } },
    });

    painelAberto.value = false;
    await nextTick();
    await nextTick();

    expect(document.activeElement).toBe(
      conectado.get('[data-guia-abrir]').element
    );
    conectado.unmount();
    alvo.remove();
  });

  // Dentro da barra lateral com cor de marca, as regras `.sidebar-branded :deep(...)`
  // deixavam o balão transparente e com texto branco sobre a página.
  it('leva o balão para fora da barra lateral', () => {
    const barra = document.createElement('aside');
    document.body.appendChild(barra);
    const wrapper = mount(GuideSidebarEntry, {
      attachTo: barra,
      global: { mocks: { $t: key => key } },
    });

    const balao = document.body.querySelector('[data-guia-intro]');
    expect(balao).not.toBeNull();
    expect(barra.contains(balao)).toBe(false);
    wrapper.unmount();
    barra.remove();
  });

  describe('com a barra lateral na cor da marca', () => {
    afterEach(() => {
      corDaMarca.value = '';
    });

    // `.sidebar-branded :deep(.bg-n-brand)` repinta de branco a 70%: com o texto
    // branco do botão azul, ele parecia desativado.
    it('o botão não usa a cor que a barra repinta e fica branco com o texto da marca', () => {
      corDaMarca.value = '#0b1e3f';
      const wrapper = montar();
      const botao = wrapper.get('[data-guia-abrir]');

      expect(botao.classes()).not.toContain('bg-n-brand');
      expect(botao.classes()).toContain('!bg-white');
      expect(botao.classes()).toContain(
        '!text-[var(--sidebar-background-color)]'
      );
      wrapper.unmount();
    });

    it('com o Guia aberto, o botão fica translúcido com texto branco', () => {
      corDaMarca.value = '#0b1e3f';
      painelAberto.value = true;
      uiSettingsRef.value = { autonomia_guide_opened: true };
      const wrapper = montar();
      const botao = wrapper.get('[data-guia-abrir]');

      expect(botao.classes()).toContain('!bg-white/15');
      expect(botao.classes()).toContain('!text-white');
      wrapper.unmount();
    });

    // #4067: branco cheio é o item da tela atual; colado em Configurações, o Guia não pode parecer selecionado.
    it('no menu novo o botão fechado tem só o contorno, sem o branco cheio do item ativo', () => {
      corDaMarca.value = '#0b1e3f';
      const wrapper = montar({ menuNovo: true });
      const botao = wrapper.get('[data-guia-abrir]');

      expect(botao.classes()).not.toContain('!bg-white');
      expect(botao.classes()).toEqual(
        expect.arrayContaining(['!bg-transparent', '!text-white', 'ring-1'])
      );
      wrapper.unmount();
    });
  });

  // #4067: colado em Configurações, o botão tem as mesmas medidas do item (ForkSidebarItem / ForkSidebarIcone).
  it('no menu novo tem a altura e o recuo do item Configurações; no menu de sempre nada muda', () => {
    const aberto = montar({ menuNovo: true });
    expect(aberto.get('[data-guia-abrir]').classes()).toEqual(
      expect.arrayContaining(['!h-11', '!px-3', '!gap-3'])
    );
    aberto.unmount();

    const recolhido = montar({ menuNovo: true, isCollapsed: true });
    expect(recolhido.get('[data-guia-abrir]').classes()).toEqual(
      expect.arrayContaining(['!h-11', '!w-11'])
    );
    recolhido.unmount();

    const antigo = montar();
    expect(antigo.get('[data-guia-abrir]').classes()).toContain('!h-10');
    antigo.unmount();
  });

  it('quem já conhece o Guia não vê balão nem ponto', () => {
    uiSettingsRef.value = {
      autonomia_guide_intro_seen: true,
      autonomia_guide_opened: true,
    };
    const wrapper = montar();
    expect(intro(wrapper).exists()).toBe(false);
    expect(ponto(wrapper).exists()).toBe(false);
    wrapper.unmount();
  });
});
