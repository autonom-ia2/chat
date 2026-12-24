import { defineComponent, h, nextTick, ref } from 'vue';
import { flushPromises, mount } from '@vue/test-utils';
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

  it('a condição nova aparece mesmo quando nasce fora da parte visível', async () => {
    window.innerWidth = 375;
    guia.value = 0;
    const condicoes = ref(2);
    const rolar = vi.fn();
    const Lista = defineComponent({
      setup() {
        const { listaDeCondicoes } = useJanelaDoFiltro();
        return () =>
          h(
            'ul',
            { ref: listaDeCondicoes },
            Array.from({ length: condicoes.value }, (_, i) =>
              h('li', { key: i, 'data-condicao': i })
            )
          );
      },
    });
    const antes = Element.prototype.scrollIntoView;
    Element.prototype.scrollIntoView = function rolarAte() {
      rolar(this.dataset.condicao);
    };
    const wrapper = mount(Lista);
    await nextTick();

    condicoes.value = 1;
    await flushPromises();
    expect(rolar).not.toHaveBeenCalled();

    condicoes.value = 3;
    await flushPromises();
    expect(rolar).toHaveBeenCalledWith('2');

    wrapper.unmount();
    Element.prototype.scrollIntoView = antes;
  });
});
