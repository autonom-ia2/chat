import { defineComponent, h, nextTick, ref } from 'vue';
import { mount } from '@vue/test-utils';
import {
  espacoDoGuia,
  guiaOcupaEspaco,
  useReservarEspaco,
} from 'dashboard/composables/useEspacoDoGuia';

const quemReserva = tamanho =>
  mount(
    defineComponent({
      setup() {
        useReservarEspaco('embaixo', tamanho);
        return () => h('div');
      },
    })
  );
const variavel = () =>
  document.documentElement.style.getPropertyValue('--guia-embaixo');

describe('useEspacoDoGuia (#4084)', () => {
  it('quem sai não apaga o lugar de quem ficou', async () => {
    const passos = ref(56);
    const primeiro = quemReserva(passos);
    const segundo = quemReserva(ref(80));
    expect(espacoDoGuia.embaixo).toBe(136);

    passos.value = 0;
    await nextTick();
    expect(variavel()).toBe('80px');

    primeiro.unmount();
    expect(variavel()).toBe('80px');
    segundo.unmount();
    expect(guiaOcupaEspaco.value).toBe(false);
    expect(variavel()).toBe('');
  });
});
