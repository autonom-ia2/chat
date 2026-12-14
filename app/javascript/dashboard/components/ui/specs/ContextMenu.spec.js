import { mount } from '@vue/test-utils';
import ContextMenu from '../ContextMenu.vue';

const mountMenu = (props = {}) =>
  mount(ContextMenu, {
    props: { x: 10, y: 20, ...props },
    slots: { default: '<button class="inside">Inside</button>' },
    global: {
      stubs: { TeleportWithDirection: { template: '<div><slot /></div>' } },
    },
  });

describe('ContextMenu', () => {
  it('closes when focus leaves the menu', async () => {
    const wrapper = mountMenu();

    await wrapper
      .find('[tabindex="0"]')
      .trigger('focusout', { relatedTarget: document.body });

    expect(wrapper.emitted('close')).toHaveLength(1);
  });

  it('stays open while focus moves within the menu', async () => {
    const wrapper = mountMenu();

    await wrapper
      .find('[tabindex="0"]')
      .trigger('focusout', { relatedTarget: wrapper.find('.inside').element });

    expect(wrapper.emitted('close')).toBeUndefined();
  });

  it('ignores focus loss when closeOnFocusOut is disabled', async () => {
    const wrapper = mountMenu({ closeOnFocusOut: false });

    await wrapper
      .find('[tabindex="0"]')
      .trigger('focusout', { relatedTarget: document.body });

    expect(wrapper.emitted('close')).toBeUndefined();
  });
});

describe('ContextMenu em tela de toque (#3363)', () => {
  const semMouse = matches => {
    window.matchMedia = vi.fn(() => ({
      matches,
      addEventListener: () => {},
      removeEventListener: () => {},
    }));
  };
  const fundo = wrapper => wrapper.find('[data-fundo-do-menu]');
  afterEach(() => {
    delete window.matchMedia;
  });

  it('tocar no fundo fecha', async () => {
    semMouse(true);
    const wrapper = mountMenu({ telaDeToque: true });
    await fundo(wrapper).trigger('click');
    expect(wrapper.emitted('close')).toHaveLength(1);
  });

  it('com mouse, ou em menu que não pediu, não há fundo', () => {
    semMouse(false);
    expect(fundo(mountMenu({ telaDeToque: true })).exists()).toBe(false);
    semMouse(true);
    expect(fundo(mountMenu()).exists()).toBe(false);
  });
});
