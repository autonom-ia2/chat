import { mount } from '@vue/test-utils';
import { defineComponent, nextTick, reactive, ref } from 'vue';
import { useGuideHighlight } from 'dashboard/store/modules/guideHighlight';
import { useReservarEspaco } from 'dashboard/composables/useEspacoDoGuia';
import GuideHighlight from '../GuideHighlight.vue';

const rota = reactive({ path: '/funil' });
vi.mock('vue-router', () => ({ useRoute: () => rota }));

const passar = async ms => {
  vi.advanceTimersByTime(ms);
  await nextTick();
};

describe('GuideHighlight', () => {
  let wrapper;

  beforeEach(() => {
    vi.useFakeTimers();
    vi.spyOn(HTMLElement.prototype, 'offsetParent', 'get').mockImplementation(
      function pai() {
        return this.isConnected ? document.body : null;
      }
    );
    vi.spyOn(Element.prototype, 'getClientRects').mockReturnValue([{}]);
    vi.spyOn(Element.prototype, 'getBoundingClientRect').mockImplementation(
      function caixa() {
        const top = Number(this.dataset.topo || 0);
        const height = Number(this.dataset.altura || 10);
        return {
          top,
          left: 0,
          right: 10,
          width: 10,
          height,
          bottom: top + height,
        };
      }
    );
    wrapper = mount(GuideHighlight, { global: { mocks: { $t: c => c } } });
  });
  afterEach(() => {
    wrapper.unmount();
    document.body.innerHTML = '';
    vi.restoreAllMocks();
    vi.useRealTimers();
  });

  const topoDoAnel = () => wrapper.find('.animate-ping').element.style.top;

  const por = html => document.body.insertAdjacentHTML('beforeend', html);
  const acender = async (nome, opcoes) => {
    useGuideHighlight().show(nome, opcoes);
    await nextTick();
    await passar(150);
  };

  it('segue pelos menus até o item, com toque ou teclado', async () => {
    por(
      '<button id="mais" data-guia-abre="novo" data-topo="106">Mais</button>'
    );
    por('<button data-guia-abre="novo" data-topo="406">Outro caminho</button>');
    await acender('novo');
    expect(topoDoAnel()).toBe('100px');

    // O toque avisa antes (pointerdown); o menu só abre no clique.
    const mais = document.getElementById('mais');
    mais.dispatchEvent(new Event('pointerdown', { bubbles: true }));
    await nextTick();
    expect(topoDoAnel()).toBe('100px');
    mais.click();
    por(
      '<button id="item" data-guia-abre="novo" data-topo="206">Abrir</button>'
    );
    await passar(150);
    expect(topoDoAnel()).toBe('200px');

    // Pelo teclado só vem o clique.
    document.getElementById('item').click();
    por('<button data-guia="novo" data-topo="306">Novo</button>');
    await passar(150);
    expect(topoDoAnel()).toBe('300px');
  });

  it('com o alvo maior que a janela, o anel e o balão ficam à vista', async () => {
    por('<div data-guia="novo" data-topo="-200" data-altura="3000"></div>');
    await acender('novo');
    const [, anel, balao] = wrapper.element.children;
    expect(anel.style.top).toBe('4px');
    expect(anel.style.height).toBe(`${window.innerHeight - 8}px`);
    expect(balao.style.top).toBe(`${window.innerHeight / 2}px`);
  });

  it('anda com o lugar quando o painel do Guia fecha ao lado', async () => {
    por('<button id="novo" data-guia="novo" data-topo="106">Novo</button>');
    await acender('novo');
    document.getElementById('novo').dataset.topo = '206';
    await passar(500);
    expect(topoDoAnel()).toBe('200px');
    await passar(8000);
    expect(wrapper.find('.animate-ping').exists()).toBe(false);
  });

  it('volta com o lugar se a tela recarrega, dentro do mesmo prazo', async () => {
    const acesa = () => wrapper.find('.animate-ping').exists();
    por('<button id="novo" data-guia="novo">Novo</button>');
    await acender('novo');
    document.getElementById('novo').remove();
    window.dispatchEvent(new Event('scroll'));
    await passar(1000);
    expect(acesa()).toBe(false);

    por('<button data-guia="novo" data-topo="206">Novo</button>');
    await passar(500);
    expect(topoDoAnel()).toBe('200px');
    await passar(7000);
    expect(acesa()).toBe(false);
  });

  it('some quando a pessoa toca em qualquer lugar', async () => {
    document.body.insertAdjacentHTML(
      'beforeend',
      '<button data-guia="novo">Novo</button>'
    );
    useGuideHighlight().show('novo');
    await nextTick();
    await passar(150);
    expect(wrapper.find('.animate-ping').exists()).toBe(true);
    document.body.dispatchEvent(new Event('pointerdown', { bubbles: true }));
    await passar(150);
    expect(wrapper.find('.animate-ping').exists()).toBe(false);
  });

  describe('a luz que fica (Primeiros passos)', () => {
    const acesa = () => wrapper.find('.animate-ping').exists();
    const tocar = async el => {
      el.dispatchEvent(new Event('pointerdown', { bubbles: true }));
      await nextTick();
    };

    beforeEach(async () => {
      por('<button id="novo" data-guia="novo"><b>Novo</b></button>');
      await acender('novo', { fica: true });
    });
    afterEach(() => {
      delete document.elementFromPoint;
    });

    it('espera a pessoa: nem o tempo nem um toque fora apagam', async () => {
      await passar(60000);
      await tocar(document.body);
      expect(acesa()).toBe(true);

      await tocar(document.querySelector('#novo b'));
      expect(acesa()).toBe(false);
    });

    it('apaga quando a pessoa sai da tela', async () => {
      rota.path = '/conversas';
      await nextTick();
      expect(acesa()).toBe(false);
    });

    it('some embaixo de uma janela e volta quando ela fecha', async () => {
      document.elementFromPoint = () => document.body;
      await passar(500);
      expect(acesa()).toBe(false);

      document.elementFromPoint = () => document.getElementById('novo');
      await passar(500);
      expect(acesa()).toBe(true);
    });

    it('apaga quando o cursor já está no lugar', async () => {
      document.getElementById('novo').focus();
      await passar(500);
      expect(acesa()).toBe(false);
    });

    it('passa do botão que abre para o lugar que apareceu sozinho', async () => {
      document.getElementById('novo').remove();
      por('<button data-guia-abre="novo" data-topo="106">Todas</button>');
      await acender('novo', { fica: true });
      expect(topoDoAnel()).toBe('100px');

      por('<div data-guia="novo" data-topo="306"></div>');
      await passar(500);
      expect(topoDoAnel()).toBe('300px');
    });

    it('segue para o lugar novo quando o antigo perde a marca e continua na tela', async () => {
      document.getElementById('novo').removeAttribute('data-guia');
      await passar(500);
      expect(acesa()).toBe(false);

      por('<button data-guia-abre="novo" data-topo="206">Para pegar</button>');
      await passar(500);
      expect(topoDoAnel()).toBe('200px');
    });

    it('espera a tela que demora a carregar, e desiste se a pessoa sai ou aperta Esc', async () => {
      const demorar = async () => {
        document.getElementById('novo')?.remove();
        await acender('novo', { fica: true });
        await passar(30000);
      };
      const chegar = async () => {
        por('<button id="novo" data-guia="novo">Novo</button>');
        await passar(500);
        return acesa();
      };
      await demorar();
      expect(await chegar()).toBe(true);

      await demorar();
      window.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape' }));
      expect(await chegar()).toBe(false);

      await demorar();
      rota.path = '/outra';
      await nextTick();
      expect(await chegar()).toBe(false);
    });

    it('onde a conversa ainda vai aparecer, diz isso sem o dedo, e o toque não apaga', async () => {
      const alvo = document.getElementById('novo');
      alvo.setAttribute('data-guia-espera', '');
      await passar(500);
      expect(wrapper.text()).toBe('AUTONOMIA_GUIDE.HIGHLIGHT_SOON');

      await tocar(alvo);
      expect(acesa()).toBe(true);

      alvo.removeAttribute('data-guia-espera');
      await passar(500);
      expect(wrapper.text()).toContain('AUTONOMIA_GUIDE.HIGHLIGHT_HERE');
    });

    it('o nome fica no estado enquanto a luz está acesa', async () => {
      expect(useGuideHighlight().state.anchor).toBe('novo');
      await tocar(document.getElementById('novo'));
      expect(useGuideHighlight().state.anchor).toBe(null);
    });

    it('não vale para o próximo destaque comum do Guia', async () => {
      await acender('novo');
      await passar(8000);
      expect(acesa()).toBe(false);
    });
  });

  it('traz o lugar de volta se o painel do Guia o empurrou para fora, e não se a pessoa rolou', async () => {
    const rolar = vi.fn();
    Element.prototype.scrollIntoView = rolar;
    por(
      '<div id="coluna"><button id="novo" data-guia="novo" data-topo="106">Novo</button></div>'
    );
    const novo = document.getElementById('novo');
    let largura = 600;
    Object.defineProperty(document.getElementById('coluna'), 'clientWidth', {
      get: () => largura,
    });
    document.elementFromPoint = () => novo;
    await acender('novo', { fica: true });
    await passar(500);
    expect(rolar).not.toHaveBeenCalled();

    largura = 300;
    novo.dataset.topo = String(window.innerHeight + 200);
    await passar(500);
    expect(rolar).toHaveBeenCalledOnce();

    novo.dataset.topo = '106';
    await passar(500);
    novo.dataset.topo = String(window.innerHeight + 200);
    await passar(500);
    expect(rolar).toHaveBeenCalledOnce();

    largura = 600;
    await passar(500);
    expect(rolar).toHaveBeenCalledOnce();

    // Coberto pelo balão do Guia até ela abrir o painel: também volta.
    novo.dataset.topo = '106';
    document.elementFromPoint = () => document.body;
    await passar(500);
    document.elementFromPoint = () => novo;
    novo.dataset.topo = String(window.innerHeight + 200);
    largura = 300;
    await passar(500);
    expect(rolar).toHaveBeenCalledTimes(2);

    // Rolou e abriu o Guia logo em seguida, antes de a luz se conferir.
    novo.dataset.topo = '106';
    await passar(500);
    novo.dataset.topo = String(window.innerHeight + 200);
    window.dispatchEvent(new Event('scroll'));
    largura = 600;
    await passar(500);
    expect(rolar).toHaveBeenCalledTimes(2);
    delete Element.prototype.scrollIntoView;
    delete document.elementFromPoint;
  });

  describe('com a barra "ver os passos" no pé do celular', () => {
    const altura = ref(0);
    const rolar = vi.fn();
    let barra;
    let novo;

    const barraCom = async px => {
      altura.value = px;
      await nextTick();
    };

    beforeEach(async () => {
      altura.value = 0;
      rolar.mockClear();
      Element.prototype.scrollIntoView = rolar;
      barra = mount(
        defineComponent({
          setup() {
            useReservarEspaco('embaixo', altura);
            return () => null;
          },
        })
      );
      por(
        `<button id="novo" data-guia="novo" data-topo="${window.innerHeight - 60}">Novo</button>`
      );
      novo = document.getElementById('novo');
      document.elementFromPoint = () => novo;
      await acender('novo', { fica: true });
    });
    afterEach(() => {
      barra.unmount();
      delete Element.prototype.scrollIntoView;
      delete document.elementFromPoint;
    });

    it('traz de volta o lugar que ela cobriu, uma vez só', async () => {
      expect(rolar).not.toHaveBeenCalled();
      await barraCom(56);
      await passar(500);
      expect(rolar).toHaveBeenCalledOnce();

      novo.dataset.topo = '106';
      await passar(500);
      await barraCom(0);
      await passar(500);
      expect(rolar).toHaveBeenCalledOnce();
    });

    it('traz de volta também o que estava rente à barra fechada', async () => {
      await barraCom(56);
      await passar(500);
      novo.dataset.topo = String(window.innerHeight - 56 - 8 - 10);
      await passar(500);
      rolar.mockClear();
      await barraCom(300);
      await passar(500);
      expect(rolar).toHaveBeenCalledOnce();
    });

    it('não puxa a tela se foi a pessoa que rolou', async () => {
      novo.dataset.topo = String(window.innerHeight + 200);
      window.dispatchEvent(new Event('scroll'));
      await barraCom(56);
      await passar(500);
      expect(rolar).not.toHaveBeenCalled();
    });

    it('o anel e o balão terminam em cima dela', async () => {
      await barraCom(56);
      novo.dataset.topo = '-200';
      novo.dataset.altura = '3000';
      await passar(500);
      const [, anel, balao] = wrapper.element.children;
      expect(anel.style.height).toBe(`${window.innerHeight - 56 - 8}px`);
      expect(parseFloat(balao.style.top)).toBeLessThan(window.innerHeight - 56);
    });
  });

  it('não rola a tela quando o lugar já está inteiro à vista', async () => {
    const rolar = vi.fn();
    Element.prototype.scrollIntoView = rolar;
    por('<button id="novo" data-guia="novo" data-topo="100">Novo</button>');
    document.elementFromPoint = () => document.getElementById('novo');
    await acender('novo');
    expect(rolar).not.toHaveBeenCalled();

    document.elementFromPoint = () => document.body;
    await acender('novo');
    expect(rolar).toHaveBeenCalledOnce();
    delete Element.prototype.scrollIntoView;
    delete document.elementFromPoint;
  });
});
