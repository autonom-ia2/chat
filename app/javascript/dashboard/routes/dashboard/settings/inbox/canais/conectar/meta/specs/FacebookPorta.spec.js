import { reactive } from 'vue';
import { mount, flushPromises, enableAutoUnmount } from '@vue/test-utils';
import FacebookPorta from '../FacebookPorta.vue';
import { criarLoja, global } from './apoio';

// #3911 — a porta do Facebook com conectar_facebook_novo: a jornada nova, ou a tela de sempre com a flag desligada.

vi.mock('vue-i18n', async () => {
  const apoio = await import('./apoio');
  return { useI18n: () => ({ t: apoio.traduzir }) };
});

const { conta } = vi.hoisted(() => ({
  conta: { pausada: false, liberado: true },
}));
vi.mock('vue-router', () => ({
  useRoute: () => ({
    name: 'settings_inboxes_page_channel',
    params: { accountId: '7', sub_page: 'facebook' },
    query: {},
  }),
  useRouter: () => ({ push: vi.fn(), replace: vi.fn() }),
}));
vi.mock('dashboard/composables/useAccount', async () => {
  const { computed } = await import('vue');
  return {
    useAccount: () => ({
      isMetaInboxCreationDisabled: computed(() => conta.pausada),
      isCloudFeatureEnabled: nome =>
        nome === 'channel_facebook' && conta.liberado,
    }),
  };
});
vi.mock('../../../../channels/Facebook.vue', () => ({
  default: { template: '<div data-tela-de-sempre />' },
}));
vi.mock('../ConectarFacebook.vue', () => ({
  default: {
    props: ['foraDoAr'],
    template: '<div data-jornada-nova :data-fora="String(foraDoAr)" />',
  },
}));

enableAutoUnmount(afterEach);

const estado = reactive({});
const montar = async () => {
  const wrapper = mount(FacebookPorta, { global: global(criarLoja(estado)) });
  await flushPromises();
  return wrapper;
};
const fora = wrapper =>
  wrapper.find('[data-jornada-nova]').attributes('data-fora');

describe('FacebookPorta', () => {
  beforeEach(() => {
    estado.flags = ['conectar_facebook_novo'];
    estado.contaCarregada = true;
    conta.pausada = false;
    conta.liberado = true;
    window.chatwootConfig = { fbAppId: 'app' };
  });

  it('com a flag, a jornada nova; sem ela, a tela de sempre', async () => {
    expect(fora(await montar())).toBe('false');
    estado.flags = [];
    const wrapper = await montar();
    expect(wrapper.find('[data-tela-de-sempre]').exists()).toBe(true);
    expect(wrapper.find('[data-jornada-nova]').exists()).toBe(false);
  });

  it.each([
    ['a criação pausada', () => Object.assign(conta, { pausada: true })],
    ['a conta sem o Facebook', () => Object.assign(conta, { liberado: false })],
    [
      'a instalação sem o aplicativo',
      () => Object.assign(window, { chatwootConfig: {} }),
    ],
  ])('com %s, a jornada nova diz que está fora do ar', async (_, mudar) => {
    mudar();
    expect(fora(await montar())).toBe('true');
  });

  it('a conta que não chega: o aviso, sem mostrar tela nenhuma por engano', async () => {
    estado.contaCarregada = false;
    const wrapper = await montar();
    expect(wrapper.find('[data-conta-nao-carregou]').exists()).toBe(true);
    expect(wrapper.find('[data-tela-de-sempre]').exists()).toBe(false);
  });
});
