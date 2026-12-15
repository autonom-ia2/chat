/* eslint-disable vue/one-component-per-file -- as telas de mentira do keep-alive vivem aqui */
import { KeepAlive, defineComponent, h, nextTick, ref } from 'vue';
import { mount } from '@vue/test-utils';
import { INTERVALO_DO_SINAL, useSinalDoSite } from '../useSinalDoSite';

// #3910 — o sinal na tela guardada pelo keep-alive das configurações. A tela do site monta depois da guardada quando o
// canal chega da busca (F5): ao voltar para ela, a consulta tem de voltar também.

const { dispatch } = vi.hoisted(() => ({
  dispatch: vi.fn(() => Promise.resolve()),
}));
vi.mock('dashboard/composables/store', () => ({
  useStore: () => ({ dispatch }),
}));

const DoSite = defineComponent({
  setup() {
    useSinalDoSite(() => 51);
    return () => h('i', { 'data-do-site': '' });
  },
});
// A rota da jornada: o canal (e com ele a tela do site) pode chegar depois.
const Jornada = defineComponent({
  props: { comCanal: Boolean },
  setup(props) {
    return () => (props.comCanal ? h(DoSite) : h('p'));
  },
});
const Outra = defineComponent({ setup: () => () => h('b') });
const Configuracoes = defineComponent({
  props: { naJornada: Boolean, comCanal: Boolean },
  setup(props) {
    return () =>
      h(KeepAlive, null, [
        props.naJornada
          ? h(Jornada, { key: 'jornada', comCanal: props.comCanal })
          : h(Outra, { key: 'outra' }),
      ]);
  },
});

beforeEach(() => {
  vi.useFakeTimers();
  dispatch.mockClear();
});
afterEach(() => vi.useRealTimers());

describe('useSinalDoSite no keep-alive', () => {
  it('a tela que monta depois da guardada volta a consultar quando reaparece', async () => {
    const wrapper = mount(Configuracoes, {
      props: { naJornada: true, comCanal: false },
    });
    await wrapper.setProps({ comCanal: true });
    expect(dispatch).toHaveBeenCalledTimes(1);

    await wrapper.setProps({ naJornada: false });
    vi.advanceTimersByTime(INTERVALO_DO_SINAL * 3);
    expect(dispatch).toHaveBeenCalledTimes(1);

    await wrapper.setProps({ naJornada: true });
    expect(dispatch).toHaveBeenCalledTimes(2);
    vi.advanceTimersByTime(INTERVALO_DO_SINAL);
    expect(dispatch).toHaveBeenCalledTimes(3);
    wrapper.unmount();
  });

  it('a que monta junto com a guardada consulta uma vez só ao entrar', async () => {
    const wrapper = mount(Configuracoes, {
      props: { naJornada: true, comCanal: true },
    });
    await wrapper.vm.$nextTick();
    expect(dispatch).toHaveBeenCalledTimes(1);
    vi.advanceTimersByTime(INTERVALO_DO_SINAL);
    expect(dispatch).toHaveBeenCalledTimes(2);
    wrapper.unmount();
  });
});

describe('useSinalDoSite com o canal chegando depois', () => {
  it('começa a consultar quando o canal do site chega (F5 em Quem atende)', async () => {
    const semCanal = ref(true);
    const Tela = defineComponent({
      setup() {
        useSinalDoSite(() => 51, { chegou: () => semCanal.value });
        return () => h('i');
      },
    });
    const wrapper = mount(Tela);
    expect(dispatch).not.toHaveBeenCalled();
    semCanal.value = false;
    await nextTick();
    expect(dispatch).toHaveBeenCalledTimes(1);
    vi.advanceTimersByTime(INTERVALO_DO_SINAL);
    expect(dispatch).toHaveBeenCalledTimes(2);
    wrapper.unmount();
  });
});
