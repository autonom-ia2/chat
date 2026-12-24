import { nextTick, ref } from 'vue';
import { mount } from '@vue/test-utils';
import {
  alturaDoTeclado,
  useVistaDoCelular,
  vistaBaixa,
} from '../useVistaDoCelular';

describe('useVistaDoCelular', () => {
  let vista;
  let ativa;
  let montado;
  const app = () => document.querySelector('#app[dir]').style;
  const mudar = novo => {
    Object.assign(vista, novo);
    vista.dispatchEvent(new Event('resize'));
  };

  beforeEach(() => {
    document.body.innerHTML = '<div id="app" dir="ltr"></div>';
    vi.spyOn(document.documentElement, 'clientHeight', 'get').mockReturnValue(
      800
    );
    vista = Object.assign(new EventTarget(), {
      height: 720,
      scale: 1,
      offsetTop: 0,
      pageTop: 0,
    });
    vi.stubGlobal('visualViewport', vista);
    ativa = ref(true);
    montado = mount({
      setup() {
        useVistaDoCelular(ativa);
        return () => null;
      },
    });
  });
  afterEach(() => {
    montado.unmount();
    vi.unstubAllGlobals();
    vi.restoreAllMocks();
  });

  it('a plataforma ocupa só o que a pessoa vê, e sobe junto com o teclado', () => {
    expect(app().height).toBe('720px');
    mudar({ height: 400, offsetTop: 60, pageTop: 60 });
    expect(app().height).toBe('400px');
    expect(app().top).toBe('60px');
    expect(alturaDoTeclado.value).toBe(340);
  });

  it('no Safari, a página sobe e a janela encolhe junto: o teclado mede o mesmo', () => {
    vi.stubGlobal('innerHeight', 678);
    mudar({ height: 470, offsetTop: 122, pageTop: 122 });
    expect(alturaDoTeclado.value).toBe(208);
  });

  it('no iPhone, a janela não encolhe com o teclado, e mesmo assim a tela é baixa', () => {
    vi.stubGlobal('innerHeight', 800);
    mudar({ height: 384 });
    expect(vistaBaixa.value).toBe(false);
    mudar({ height: 330 });
    expect(vistaBaixa.value).toBe(true);
  });

  it('o zoom dos dedos não encolhe a plataforma', () => {
    mudar({ height: 360, scale: 2, offsetTop: 90, pageTop: 90 });
    expect(app().height).toBe('720px');
    expect(app().top).toBe('0px');
  });

  it('acabou a conversa, a tela volta a ser como era', async () => {
    mudar({ height: 400 });
    ativa.value = false;
    await nextTick();
    expect([app().height, app().top, app().position]).toEqual(['', '', '']);
    expect(alturaDoTeclado.value).toBe(0);
    mudar({ height: 300 });
    expect(app().height).toBe('');
  });
});
