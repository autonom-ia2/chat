import { nextTick, ref } from 'vue';
import { mount } from '@vue/test-utils';
import GuiaNoCabecalho from '../GuiaNoCabecalho.vue';

// #3192 — no celular, na conversa aberta, o Guia mora no cabeçalho.
const painelAberto = ref(false);
const abrir = vi.fn(() => {
  painelAberto.value = true;
});
const fechar = vi.fn(() => {
  painelAberto.value = false;
});
vi.mock('dashboard/composables/usePainelDoGuia', () => ({
  usePainelDoGuia: () => ({ aberto: painelAberto, abrir, fechar }),
}));
vi.mock('dashboard/composables/useUISettings', () => ({
  useUISettings: () => ({ uiSettings: ref({}), updateUISettings: vi.fn() }),
}));
const rota = { name: 'inbox_conversation', meta: {}, query: {} };
vi.mock('vue-router', () => ({ useRoute: () => rota }));
const disponivel = ref(true);
vi.mock('dashboard/composables/store', () => ({
  useMapGetter: getter => {
    if (getter === 'accounts/getAccount') {
      return ref(() => ({ autonomia_guide_available: disponivel.value }));
    }
    return ref(1);
  },
}));

const montar = (opcoes = {}) => mount(GuiaNoCabecalho, opcoes);

describe('GuiaNoCabecalho (#3192)', () => {
  beforeEach(() => {
    painelAberto.value = false;
    disponivel.value = true;
    rota.meta = {};
  });

  afterEach(() => vi.clearAllMocks());

  it('só aparece no celular, com o nome escrito', () => {
    const wrapper = montar();
    const caixa = wrapper.get('[data-guia-cabecalho]');
    expect(caixa.classes()).toContain('md:hidden');
    expect(caixa.text()).toContain('AUTONOMIA_GUIDE.HEADER.NAME');
    expect(wrapper.get('button').attributes('aria-label')).toBe(
      'AUTONOMIA_GUIDE.LAUNCHER_LABEL'
    );
    wrapper.unmount();
  });

  it('abre o Guia', async () => {
    const wrapper = montar();
    await wrapper.get('button').trigger('click');
    expect(abrir).toHaveBeenCalledTimes(1);
    wrapper.unmount();
  });

  it('mostra o ponto até a primeira abertura', () => {
    const wrapper = montar();
    expect(wrapper.find('[data-guia-ponto]').exists()).toBe(true);
    wrapper.unmount();
  });

  it('não aparece sem Guia na conta nem com o painel aberto', () => {
    disponivel.value = false;
    const semGuia = montar();
    expect(semGuia.get('[data-guia-cabecalho]').isVisible()).toBe(false);
    semGuia.unmount();

    disponivel.value = true;
    painelAberto.value = true;
    const aberto = montar();
    expect(aberto.get('[data-guia-cabecalho]').isVisible()).toBe(false);
    aberto.unmount();
  });

  it('voltar a aparecer sem o painel fechar não rouba o foco', async () => {
    disponivel.value = false;
    const outro = document.createElement('button');
    document.body.appendChild(outro);
    const wrapper = montar({ attachTo: document.body });
    outro.focus();

    disponivel.value = true;
    await nextTick();
    await nextTick();
    expect(wrapper.get('[data-guia-cabecalho]').isVisible()).toBe(true);
    expect(document.activeElement).toBe(outro);
    wrapper.unmount();
    outro.remove();
  });

  it('fechar o painel devolve o foco ao botão', async () => {
    painelAberto.value = true;
    const wrapper = montar({ attachTo: document.body });
    painelAberto.value = false;
    await nextTick();
    await nextTick();
    expect(document.activeElement).toBe(wrapper.get('button').element);
    wrapper.unmount();
  });
});
