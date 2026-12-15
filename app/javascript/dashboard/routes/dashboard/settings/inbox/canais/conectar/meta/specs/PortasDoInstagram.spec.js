import { reactive } from 'vue';
import { mount, flushPromises, enableAutoUnmount } from '@vue/test-utils';
import InstagramPorta from '../InstagramPorta.vue';
import AgentesPorta from '../AgentesPorta.vue';
import { INSTAGRAM, criarLoja, global } from './apoio';

// #3911 — as duas portas do Instagram com conectar_meta_novo: Adicionar canal › Instagram abre a jornada nova (ou a
// tela de sempre, desligada), e a volta do login em "agentes" segue para Quem atende só com a flag e um canal do
// Instagram.

vi.mock('vue-i18n', async () => {
  const apoio = await import('./apoio');
  return {
    useI18n: () => ({ t: apoio.traduzir, locale: { value: 'pt_BR' } }),
    I18nT: apoio.I18nT,
  };
});

const { rota, replace, conta } = vi.hoisted(() => ({
  rota: { name: '', params: {}, query: {} },
  replace: vi.fn(),
  conta: { pausada: false, liberado: true },
}));
vi.mock('vue-router', () => ({
  useRoute: () => rota,
  useRouter: () => ({ push: vi.fn(), replace }),
}));
vi.mock('dashboard/composables/useAccount', async () => {
  const { computed } = await import('vue');
  return {
    useAccount: () => ({
      isMetaInboxCreationDisabled: computed(() => conta.pausada),
      isCloudFeatureEnabled: () => conta.liberado,
    }),
  };
});
vi.mock('../../../../channels/Instagram.vue', () => ({
  default: { template: '<div data-tela-de-sempre />' },
}));
vi.mock('../../../../AddAgents.vue', () => ({
  default: { template: '<div data-agentes-de-sempre />' },
}));
vi.mock('../ConectarInstagram.vue', () => ({
  default: {
    props: ['foraDoAr'],
    template: '<div data-jornada-nova :data-fora="String(foraDoAr)" />',
  },
}));

// A loja é reativa: uma porta montada no teste anterior reagiria à troca de estado do seguinte.
enableAutoUnmount(afterEach);

const estado = reactive({});
const buscarConta = vi.fn();
const buscarCanais = vi.fn();
const montar = async (componente, params) => {
  rota.params = { accountId: '7', ...params };
  const wrapper = mount(componente, {
    global: global(
      criarLoja(estado, {
        'accounts/get': buscarConta,
        'inboxes/get': buscarCanais,
      })
    ),
  });
  await flushPromises();
  return wrapper;
};

describe('InstagramPorta', () => {
  beforeEach(() => {
    estado.flags = ['conectar_meta_novo'];
    estado.contaCarregada = true;
    conta.pausada = false;
    conta.liberado = true;
    buscarConta.mockReset();
  });

  it('com a flag, a jornada nova', async () => {
    const wrapper = await montar(InstagramPorta, { sub_page: 'instagram' });
    expect(wrapper.find('[data-jornada-nova]').attributes('data-fora')).toBe(
      'false'
    );
    expect(wrapper.find('[data-tela-de-sempre]').exists()).toBe(false);
  });

  it('com a criação pausada, a jornada nova diz que está fora do ar', async () => {
    conta.pausada = true;
    const wrapper = await montar(InstagramPorta, { sub_page: 'instagram' });
    expect(wrapper.find('[data-jornada-nova]').attributes('data-fora')).toBe(
      'true'
    );
  });

  it('sem a flag, a tela de sempre', async () => {
    estado.flags = [];
    const wrapper = await montar(InstagramPorta, { sub_page: 'instagram' });
    expect(wrapper.find('[data-tela-de-sempre]').exists()).toBe(true);
    expect(wrapper.find('[data-jornada-nova]').exists()).toBe(false);
  });

  it('a conta que não chega: o aviso e o buscar de novo', async () => {
    estado.contaCarregada = false;
    const wrapper = await montar(InstagramPorta, { sub_page: 'instagram' });
    expect(wrapper.find('[data-conta-nao-carregou]').exists()).toBe(true);
    expect(wrapper.find('[data-tela-de-sempre]').exists()).toBe(false);
    buscarConta.mockImplementationOnce(() => {
      estado.contaCarregada = true;
    });
    await wrapper.find('[data-buscar-conta]').trigger('click');
    await flushPromises();
    expect(buscarConta).toHaveBeenCalledTimes(2);
    expect(wrapper.find('[data-jornada-nova]').exists()).toBe(true);
  });
});

describe('AgentesPorta', () => {
  beforeEach(() => {
    estado.flags = ['conectar_meta_novo'];
    estado.contaCarregada = true;
    estado.caixas = [INSTAGRAM, { id: 9, channel_type: 'Channel::Api' }];
    replace.mockClear();
    buscarCanais.mockReset();
  });

  it('Instagram com a flag: segue para Quem atende, sem piscar a tela de sempre', async () => {
    const wrapper = await montar(AgentesPorta, { inbox_id: '61' });
    expect(replace).toHaveBeenCalledWith({
      name: 'settings_inboxes_quem_atende',
      params: { accountId: '7', inbox_id: '61' },
    });
    expect(wrapper.find('[data-agentes-de-sempre]').exists()).toBe(false);
  });

  it('Instagram sem a flag: a tela de sempre', async () => {
    estado.flags = [];
    const wrapper = await montar(AgentesPorta, { inbox_id: '61' });
    expect(replace).not.toHaveBeenCalled();
    expect(wrapper.find('[data-agentes-de-sempre]').exists()).toBe(true);
  });

  it('outro canal, mesmo com a flag: a tela de sempre', async () => {
    const wrapper = await montar(AgentesPorta, { inbox_id: '9' });
    expect(replace).not.toHaveBeenCalled();
    expect(wrapper.find('[data-agentes-de-sempre]').exists()).toBe(true);
  });

  it('o canal que ainda não está na loja: busca e depois decide', async () => {
    estado.caixas = [];
    buscarCanais.mockImplementation(() => {
      estado.caixas = [INSTAGRAM];
    });
    await montar(AgentesPorta, { inbox_id: '61' });
    expect(buscarCanais).toHaveBeenCalled();
    expect(replace).toHaveBeenCalledWith(
      expect.objectContaining({ name: 'settings_inboxes_quem_atende' })
    );
  });
});
