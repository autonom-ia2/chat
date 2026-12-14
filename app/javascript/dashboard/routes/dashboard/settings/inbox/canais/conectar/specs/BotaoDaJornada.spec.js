// #3762 — o botão da jornada com `para` continua um link de verdade (endereço no href), com `href` vira link comum, e
// sem os dois é um botão.
import { mount, flushPromises } from '@vue/test-utils';
import { createRouter, createMemoryHistory } from 'vue-router';
import BotaoDaJornada from '../BotaoDaJornada.vue';

const roteador = () =>
  createRouter({
    history: createMemoryHistory(),
    routes: [
      { path: '/', component: { template: '<div />' } },
      {
        path: '/canal/:inboxId',
        name: 'canal',
        component: { template: '<div />' },
      },
    ],
  });

const montar = async props => {
  const router = roteador();
  router.push('/');
  await router.isReady();
  const wrapper = mount(BotaoDaJornada, {
    props: { rotulo: 'Abrir', ...props },
    global: { plugins: [router] },
  });
  await flushPromises();
  return wrapper;
};

describe('BotaoDaJornada', () => {
  it('com `para`, o link leva o endereço do roteador no href', async () => {
    const wrapper = await montar({
      para: { name: 'canal', params: { inboxId: 12 } },
    });
    expect(wrapper.element.tagName).toBe('A');
    expect(wrapper.attributes('href')).toBe('/canal/12');
  });

  it('com `href`, é um link comum, sem type nem disabled', async () => {
    const wrapper = await montar({ href: 'mailto:ana@exemplo.com' });
    expect(wrapper.element.tagName).toBe('A');
    expect(wrapper.attributes('href')).toBe('mailto:ana@exemplo.com');
    expect(wrapper.attributes('type')).toBeUndefined();
    expect(wrapper.attributes('disabled')).toBeUndefined();
  });

  it('sem os dois, é um botão', async () => {
    const wrapper = await montar({});
    expect(wrapper.element.tagName).toBe('BUTTON');
    expect(wrapper.attributes('href')).toBeUndefined();
  });
});
