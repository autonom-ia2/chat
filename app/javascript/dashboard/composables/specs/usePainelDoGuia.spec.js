import { ref } from 'vue';

// #4084 (3.5) — o Guia aberto é deste aparelho, não da pessoa.
const uiSettings = ref({});
const updateUISettings = vi.fn();
vi.mock('dashboard/composables/useUISettings', () => ({
  useUISettings: () => ({ uiSettings, updateUISettings }),
}));

const largura = window.innerWidth;
const pagina = async (tela, preferencias = {}) => {
  window.innerWidth = tela;
  uiSettings.value = preferencias;
  vi.resetModules();
  const modulo = await import('dashboard/composables/usePainelDoGuia');
  return modulo.usePainelDoGuia();
};

describe('usePainelDoGuia', () => {
  beforeEach(() => {
    window.localStorage.clear();
    updateUISettings.mockClear();
  });
  afterAll(() => {
    window.innerWidth = largura;
  });

  it('no computador, quem deixou aberto encontra aberto ao voltar', async () => {
    (await pagina(1280)).abrir();
    expect((await pagina(1280)).aberto.value).toBe(true);

    (await pagina(1280)).fechar();
    expect((await pagina(1280)).aberto.value).toBe(false);
  });

  it('na primeira vez, o computador herda o que valia antes; depois vale o dele', async () => {
    const antes = { is_autonomia_guide_panel_open: true };
    const painel = await pagina(1280, antes);
    expect(painel.aberto.value).toBe(true);

    painel.fechar();
    expect((await pagina(1280, antes)).aberto.value).toBe(false);
  });

  it('aberto no computador não abre sozinho no celular', async () => {
    const painel = await pagina(390, { is_autonomia_guide_panel_open: true });
    expect(painel.aberto.value).toBe(false);

    painel.abrir();
    expect(painel.aberto.value).toBe(true);
    expect((await pagina(390)).aberto.value).toBe(false);
  });

  it('abrir tira o copiloto e o contato, e não grava o painel na pessoa', async () => {
    (await pagina(1280)).abrir({ autonomia_guide_opened: true });

    expect(updateUISettings).toHaveBeenCalledWith({
      is_autonomia_copilot_panel_open: false,
      is_contact_sidebar_open: false,
      autonomia_guide_opened: true,
    });
  });
});
