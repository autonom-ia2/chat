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
        return { top, left: 0, width: 10, height: 10 };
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

  it('aponta o menu e, ao abrir, segue para o item de dentro', async () => {
    document.body.insertAdjacentHTML(
      'beforeend',
      '<button data-guia-abre="novo" data-topo="106">Menu</button>'
    );
    useGuideHighlight().show('novo');
    await nextTick();
    await passar(150);
    expect(topoDoAnel()).toBe('100px');

    const menu = document.querySelector('[data-guia-abre]');
    menu.dispatchEvent(new Event('pointerdown', { bubbles: true }));
    document.body.insertAdjacentHTML(
      'beforeend',
      '<button data-guia="novo" data-topo="206">Novo</button>'
    );
    await passar(150);
    expect(topoDoAnel()).toBe('200px');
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
