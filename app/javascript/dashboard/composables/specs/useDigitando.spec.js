import { defineComponent, h, nextTick } from 'vue';
import { mount } from '@vue/test-utils';
import { useDigitando } from 'dashboard/composables/useDigitando';

// #4084 — a barra dos passos sai enquanto o teclado do celular está na tela.
describe('useDigitando', () => {
  const original = window.visualViewport;
  let vista;
  let digitando;
  let wrapper;
  let campo;
  const teclado = async altura => {
    vista.height = window.innerHeight - altura;
    vista.dispatchEvent(new Event('resize'));
    await nextTick();
  };

  beforeEach(() => {
    vi.useFakeTimers();
    vista = Object.assign(new EventTarget(), {
      height: window.innerHeight,
      scale: 1,
    });
    Object.defineProperty(window, 'visualViewport', {
      value: vista,
      configurable: true,
    });
    campo = document.body.appendChild(document.createElement('input'));
    wrapper = mount(
      defineComponent({
        setup() {
          digitando = useDigitando();
          return () => h('div');
        },
      })
    );
  });
  afterEach(() => {
    wrapper.unmount();
    campo.remove();
    vi.useRealTimers();
    Object.defineProperty(window, 'visualViewport', {
      value: original,
      configurable: true,
    });
  });

  it('descer o teclado sem sair do campo já conta como terminar', async () => {
    campo.focus();
    await teclado(300);
    expect(digitando.value).toBe(true);

    await teclado(0);
    expect(digitando.value).toBe(true);
    vi.advanceTimersByTime(300);
    expect(digitando.value).toBe(false);

    // Tocou no mesmo campo: o teclado sobe sem novo foco.
    await teclado(300);
    expect(digitando.value).toBe(true);
  });

  it('com o foco no campo e o teclado ainda subindo, segue escrevendo', async () => {
    campo.focus();
    vi.advanceTimersByTime(900);
    expect(digitando.value).toBe(true);
    await teclado(300);
    vi.advanceTimersByTime(5000);
    expect(digitando.value).toBe(true);
  });

  it('campo que ganhou foco sem abrir teclado não esconde a barra', () => {
    campo.focus();
    vi.advanceTimersByTime(1000);
    expect(digitando.value).toBe(false);
  });

  it('zoom de pinça não é teclado', async () => {
    vista.height = window.innerHeight / 2;
    vista.scale = 2;
    vista.dispatchEvent(new Event('resize'));
    campo.focus();
    vi.advanceTimersByTime(1000);
    expect(digitando.value).toBe(false);
  });

  it('saiu do campo com o teclado ainda na tela: espera ele descer', async () => {
    campo.focus();
    await teclado(300);
    campo.blur();
    vi.advanceTimersByTime(600);
    expect(digitando.value).toBe(true);

    await teclado(0);
    vi.advanceTimersByTime(300);
    expect(digitando.value).toBe(false);
  });
});
