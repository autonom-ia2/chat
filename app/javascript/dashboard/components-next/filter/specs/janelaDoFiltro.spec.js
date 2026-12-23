import { defineComponent, h, nextTick, ref } from 'vue';
import { mount } from '@vue/test-utils';
import { useReservarEspaco } from 'dashboard/composables/useEspacoDoGuia';
import { useJanelaDoFiltro } from '../janelaDoFiltro';

// #4084 — o filtro cabe no lugar que sobra, com ou sem o Guia na tela.
describe('useJanelaDoFiltro', () => {
  const largura = window.innerWidth;
  const guia = ref(0);
  const Tela = defineComponent({
    setup() {
      useReservarEspaco('aoLado', guia);
      const { classeDaJanela } = useJanelaDoFiltro();
      return () => h('div', { class: classeDaJanela.value });
    },
  });
  const abrir = async (tela, aoLado) => {
    window.innerWidth = tela;
    guia.value = aoLado;
    const wrapper = mount(Tela);
    await nextTick();
    return wrapper;
  };
  afterAll(() => {
    window.innerWidth = largura;
  });

  it.each([
    ['celular', 390, 0, true],
    ['celular deitado, com ou sem a barra dos passos', 667, 0, true],
    ['computador estreito com o Guia ao lado', 1024, 400, true],
    ['computador sem o Guia', 1024, 0, false],
    ['computador comum com o Guia ao lado', 1440, 400, true],
    ['tela larga com o Guia ao lado', 1920, 520, false],
  ])('%s', async (_, tela, aoLado, ocupaAPagina) => {
    const wrapper = await abrir(tela, aoLado);
    expect(wrapper.classes('fixed')).toBe(ocupaAPagina);
    wrapper.unmount();
  });
});
