import { mount } from '@vue/test-utils';
import { nextTick } from 'vue';
import { useGuideHighlight } from 'dashboard/store/modules/guideHighlight';
import GuideHighlight from '../GuideHighlight.vue';

const passar = async ms => {
  vi.advanceTimersByTime(ms);
  await nextTick();
};

describe('GuideHighlight', () => {
  let wrapper;

  beforeEach(() => {
    vi.useFakeTimers();
    vi.spyOn(HTMLElement.prototype, 'offsetParent', 'get').mockReturnValue(
      document.body
    );
    vi.spyOn(Element.prototype, 'getClientRects').mockReturnValue([{}]);
    vi.spyOn(Element.prototype, 'getBoundingClientRect').mockImplementation(
      function caixa() {
        const top = Number(this.dataset.topo || 0);
        const height = Number(this.dataset.altura || 10);
        return { top, left: 0, width: 10, height, bottom: top + height };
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
  const acender = async nome => {
    useGuideHighlight().show(nome);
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
    expect(balao.style.top).toBe('12px');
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
});
