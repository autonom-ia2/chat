import { nextTick } from 'vue';
import { flushPromises, mount } from '@vue/test-utils';
import { createPinia, setActivePinia } from 'pinia';
import { daLigacao, useLigacoesWahaStore } from 'dashboard/stores/ligacoesWaha';
import { ESTADOS } from '../estados';
import { lugarNaConversa } from '../lugarDaLigacao';
import JanelaDaLigacaoWaha from '../JanelaDaLigacaoWaha.vue';

// #4168 — com a conversa da ligação aberta, o cartão mora nela; uma gaveta por
// cima da conversa o esconderia, então ele flutua até a gaveta fechar.
const mocks = vi.hoisted(() => ({
  algoNaFrente: null,
  gavetaAberta: null,
  noMeio: null,
  api: { colegas: vi.fn(), passar: vi.fn() },
}));
vi.mock('dashboard/composables/useJanelaAberta', async () => {
  const { ref } = await import('vue');
  mocks.algoNaFrente = ref(false);
  mocks.gavetaAberta = ref(false);
  mocks.noMeio = ref(false);
  return { useJanelaAberta: () => mocks };
});
vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: chave => chave }) }));
vi.mock('vue-router', () => ({
  useRoute: () => ({ params: { conversation_id: '9' }, query: {} }),
  useRouter: () => ({ push: vi.fn() }),
}));
vi.mock('vuex', () => ({
  useStore: () => ({ getters: { getCurrentAccountId: 1 }, dispatch: vi.fn() }),
}));
vi.mock('dashboard/api/ligacoesWaha', () => ({ default: mocks.api }));
vi.mock('../CartaoDaLigacao.vue', () => ({
  default: {
    name: 'Cartao',
    template: '<button data-atender>Atender</button>',
  },
}));

describe('JanelaDaLigacaoWaha', () => {
  let wrapper;
  let conversa;
  const largura = window.innerWidth;
  const montar = extra => {
    const pinia = createPinia();
    setActivePinia(pinia);
    useLigacoesWahaStore().ligacoes = [
      { ...daLigacao({ id: 1, conversation_display_id: 9 }), ...extra },
    ];
    wrapper = mount(JanelaDaLigacaoWaha, {
      attachTo: document.body,
      global: { plugins: [pinia] },
    });
  };
  const abrirGaveta = async aberta => {
    mocks.algoNaFrente.value = aberta;
    mocks.gavetaAberta.value = aberta;
    await nextTick();
  };

  beforeEach(() => {
    vi.spyOn(HTMLMediaElement.prototype, 'play').mockResolvedValue();
    vi.spyOn(HTMLMediaElement.prototype, 'pause').mockImplementation(() => {});
    conversa = document.createElement('div');
    document.body.append(conversa);
    lugarNaConversa.value = conversa;
  });
  afterEach(async () => {
    await abrirGaveta(false);
    wrapper.unmount();
    lugarNaConversa.value = null;
    conversa.remove();
    window.innerWidth = largura;
  });

  it('sai da conversa quando uma gaveta abre e volta quando ela fecha', async () => {
    montar();
    await nextTick();
    expect(conversa.querySelector('[data-atender]')).not.toBeNull();

    await abrirGaveta(true);
    expect(conversa.querySelector('[data-atender]')).toBeNull();
    expect(wrapper.element.querySelector('[data-atender]')).not.toBeNull();

    await abrirGaveta(false);
    expect(conversa.querySelector('[data-atender]')).not.toBeNull();
  });

  it('sai da conversa quando há outra ligação na tela, que o cobriria', async () => {
    montar();
    await nextTick();

    const atender = conversa.querySelector('[data-atender]');
    atender.focus();

    await wrapper.setProps({ comOutra: true });
    await nextTick();
    expect(wrapper.element.contains(atender)).toBe(true);
    expect(document.activeElement).toBe(atender);

    await wrapper.setProps({ comOutra: false });
    await nextTick();
    expect(conversa.contains(atender)).toBe(true);
    expect(document.activeElement).toBe(atender);
  });

  it('a gaveta não traz de volta o cartão que a agente de IA já atendeu', async () => {
    montar({ estado: ESTADOS.POR_COLEGA, agenteIa: true });
    await abrirGaveta(true);
    expect(document.querySelector('[data-atender]')).toBeNull();
  });

  it('no celular, em ligação, desce para não tapar o campo da gaveta', async () => {
    window.innerWidth = 390;
    montar({ estado: ESTADOS.EM_LIGACAO, inicio: Date.now() });
    await nextTick();
    expect(wrapper.find('.fixed').classes().join(' ')).toContain(
      'top-[min(6rem'
    );

    await abrirGaveta(true);
    expect(wrapper.find('.fixed').classes()).toContain(
      '[--pe:calc(7.5rem+var(--guia-embaixo,0px)+var(--outra-ligacao,0px))]'
    );
  });

  it('o outro cartão abriu o teclado: em ligação, vira a barra fina logo acima dele', async () => {
    window.innerWidth = 390;
    lugarNaConversa.value = null;
    montar({ estado: ESTADOS.EM_LIGACAO, inicio: Date.now() });
    const pequeno = () =>
      wrapper.element.querySelector('[data-atender]').getAttribute('pequeno');
    expect(pequeno()).toBe('false');

    await wrapper.setProps({ apertada: true });
    expect(pequeno()).toBe('true');
    expect(wrapper.find('.fixed').classes().join(' ')).not.toContain(
      'top-[min(6rem'
    );

    await wrapper.setProps({ apertada: false });
    expect(pequeno()).toBe('false');
  });

  it('no celular deitado, o cartão que toca fica no pé da tela, à frente da barra da voz', () => {
    window.innerWidth = 750;
    lugarNaConversa.value = null;
    montar();
    expect(wrapper.find('.fixed').classes()).toContain(
      '[@media(max-height:31rem)]:!bottom-2'
    );
  });

  it('no celular, em ligação, vira a barra fina com algo aberto, e respeita quem toca em "Abrir"', async () => {
    window.innerWidth = 390;
    montar({ estado: ESTADOS.EM_LIGACAO, inicio: Date.now() });
    const cartao = () => wrapper.element.querySelector('[data-atender]');
    const pequeno = () => cartao()?.getAttribute('pequeno') === 'true';

    await abrirGaveta(true);
    expect(pequeno()).toBe(true);

    cartao().dispatchEvent(new Event('aumentar'));
    await nextTick();
    expect(pequeno()).toBe(false);

    await abrirGaveta(false);
    await abrirGaveta(true);
    expect(pequeno()).toBe(true);
    expect(useLigacoesWahaStore().ligacoes[0].pequeno).toBe(false);
  });

  it('num notebook, vira a barra sobre a janela do meio da tela, e não sobre a gaveta', async () => {
    window.innerWidth = 1366;
    montar({ estado: ESTADOS.EM_LIGACAO, inicio: Date.now() });
    const tamanho = () =>
      wrapper.element.querySelector('[data-atender]').getAttribute('pequeno');

    await abrirGaveta(true);
    expect(tamanho()).toBe('false');

    mocks.noMeio.value = true;
    await nextTick();
    expect(tamanho()).toBe('true');
    mocks.noMeio.value = false;
  });

  it('no computador, o cartão fica do tamanho que a pessoa deixou', async () => {
    window.innerWidth = 1440;
    montar({ estado: ESTADOS.EM_LIGACAO, inicio: Date.now() });
    await abrirGaveta(true);
    expect(
      wrapper.element.querySelector('[data-atender]').getAttribute('pequeno')
    ).toBe('false');
  });

  describe('o colega escolhido ficou ocupado', () => {
    const JOAO = { id: 1, nome: 'João Silva' };
    const OUTRO = { id: 2, nome: 'João Silva' };
    const resposta = (livres, ocupados = []) => ({
      data: { livres, ocupados },
    });
    const recusar = async () => {
      mocks.api.passar.mockRejectedValueOnce({
        response: { status: 409, data: { error: 'colega_ocupado' } },
      });
      wrapper.findComponent({ name: 'Cartao' }).vm.$emit('passar', {
        id: JOAO.id,
        modo: 'direto',
      });
      await flushPromises();
    };
    const ligacao = () => useLigacoesWahaStore().ligacoes[0];

    it('a lista que saiu antes da recusa e chega depois não apaga o aviso', async () => {
      let atrasada;
      mocks.api.colegas
        .mockResolvedValueOnce(resposta([JOAO, OUTRO]))
        .mockReturnValueOnce(
          new Promise(resolve => {
            atrasada = resolve;
          })
        )
        .mockResolvedValueOnce(resposta([OUTRO], [JOAO]));
      montar({ estado: ESTADOS.EM_LIGACAO, inicio: Date.now() });
      const cartao = wrapper.findComponent({ name: 'Cartao' });
      cartao.vm.$emit('lista', true);
      await flushPromises();
      cartao.vm.$emit('lista', true);
      await recusar();
      atrasada(resposta([JOAO, OUTRO]));
      await flushPromises();

      expect(ligacao().ficouOcupado).toBe('João Silva');
      expect(ligacao().colegas.map(c => [c.id, c.situacao])).toEqual([
        [2, 'livre'],
        [1, 'ocupado'],
      ]);
    });

    it('o aviso sai quando a pessoa volta, não por causa de outra com o mesmo nome', async () => {
      mocks.api.colegas
        .mockResolvedValueOnce(resposta([JOAO, OUTRO]))
        .mockResolvedValueOnce(resposta([OUTRO], [JOAO]))
        .mockResolvedValueOnce(resposta([JOAO, OUTRO]));
      montar({ estado: ESTADOS.EM_LIGACAO, inicio: Date.now() });
      const cartao = wrapper.findComponent({ name: 'Cartao' });
      cartao.vm.$emit('lista', true);
      await flushPromises();
      await recusar();
      expect(ligacao().ficouOcupado).toBe('João Silva');

      cartao.vm.$emit('lista', true);
      await flushPromises();
      expect(ligacao().ficouOcupado).toBe('');
    });
  });
});
