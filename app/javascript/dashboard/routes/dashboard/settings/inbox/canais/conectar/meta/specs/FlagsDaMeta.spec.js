import { defineComponent, h, reactive } from 'vue';
import { mount, flushPromises, enableAutoUnmount } from '@vue/test-utils';
import FacebookPorta from '../FacebookPorta.vue';
import InstagramPorta from '../InstagramPorta.vue';
import ProntoDaMeta from '../ProntoDaMeta.vue';
import { ROTAS, jornadaLigadaNaRota } from '../../jornada';
import { useCanalDaJornada } from '../../useCanalDaJornada';
import { INSTAGRAM, PAGINA, criarLoja, destino, global } from './apoio';

// #3911 — o Instagram (conectar_meta_novo) e o Facebook (conectar_facebook_novo) ligam separados: as quatro combinações,
// na porta de cada um, em Quem atende e Pronto, e na sugestão de conectar o Instagram no Pronto do Facebook.

vi.mock('vue-i18n', async () => {
  const apoio = await import('./apoio');
  return { useI18n: () => ({ t: apoio.traduzir }), I18nT: apoio.I18nT };
});
vi.mock('dashboard/api/inbox/conversation', () => ({
  default: { meta: async () => ({ data: { meta: { all_count: 0 } } }) },
}));

const { rota, replace } = vi.hoisted(() => ({
  rota: { name: '', params: {}, query: {} },
  replace: vi.fn(),
}));
vi.mock('vue-router', () => ({
  useRoute: () => rota,
  useRouter: () => ({ push: vi.fn(), replace }),
}));
vi.mock('dashboard/composables/useAccount', async () => {
  const { computed } = await import('vue');
  return {
    useAccount: () => ({
      accountId: computed(() => 7),
      isMetaInboxCreationDisabled: computed(() => false),
      isCloudFeatureEnabled: nome =>
        ['channel_facebook', 'channel_instagram'].includes(nome),
    }),
  };
});
vi.mock('../../../../channels/Facebook.vue', () => ({
  default: { template: '<div data-de-sempre />' },
}));
vi.mock('../../../../channels/Instagram.vue', () => ({
  default: { template: '<div data-de-sempre />' },
}));
vi.mock('../ConectarFacebook.vue', () => ({
  default: { props: ['foraDoAr'], template: '<div data-nova />' },
}));
vi.mock('../ConectarInstagram.vue', () => ({
  default: { props: ['foraDoAr'], template: '<div data-nova />' },
}));

enableAutoUnmount(afterEach);
const configDeAntes = window.chatwootConfig;
afterEach(() => {
  window.chatwootConfig = configDeAntes;
});

const estado = reactive({});
const montar = async (componente, props) => {
  const wrapper = mount(componente, {
    props,
    global: global(criarLoja(estado)),
  });
  await flushPromises();
  return wrapper;
};
// A jornada nova, ou a tela de sempre: nunca as duas, nunca nenhuma.
const abreANova = async porta => {
  const wrapper = await montar(porta);
  const nova = wrapper.find('[data-nova]').exists();
  expect(wrapper.find('[data-de-sempre]').exists()).toBe(!nova);
  return nova;
};

// Quem atende e Pronto decidem por aqui: com a flag do canal desligada, a pessoa vai para as configurações do canal.
const Passo = defineComponent({
  setup() {
    useCanalDaJornada();
    return () => h('div');
  },
});
const saiDaJornada = async caixa => {
  replace.mockReset();
  rota.params = { accountId: '7', inbox_id: String(caixa.id) };
  await montar(Passo);
  if (!replace.mock.calls.length) return false;
  expect(replace).toHaveBeenCalledWith({
    name: 'settings_inbox_show',
    params: { accountId: 7, inboxId: caixa.id },
  });
  return true;
};

describe.each([
  ['nenhuma flag', [], false, false],
  ['só a do Instagram', ['conectar_meta_novo'], true, false],
  ['só a do Facebook', ['conectar_facebook_novo'], false, true],
  ['as duas', ['conectar_meta_novo', 'conectar_facebook_novo'], true, true],
])('%s', (_nome, flags, instagram, facebook) => {
  beforeEach(() => {
    estado.flags = flags;
    estado.caixas = [INSTAGRAM, PAGINA];
    window.chatwootConfig = { fbAppId: 'app', instagramAppId: 'app' };
    Object.assign(rota, { name: '', params: { accountId: '7' }, query: {} });
  });

  it('cada porta abre a jornada nova só com a flag dela', async () => {
    expect(await abreANova(InstagramPorta)).toBe(instagram);
    expect(await abreANova(FacebookPorta)).toBe(facebook);
  });

  it('o topo novo em volta do formulário segue a mesma flag', () => {
    const ligada = flag => flags.includes(flag);
    const formulario = canal => ({
      name: 'settings_inboxes_page_channel',
      params: { sub_page: canal },
    });
    expect(jornadaLigadaNaRota(formulario('instagram'), ligada)).toBe(
      instagram
    );
    expect(jornadaLigadaNaRota(formulario('facebook'), ligada)).toBe(facebook);
  });

  it.each([ROTAS.QUEM, ROTAS.PRONTO])(
    '%s: cada canal fica na jornada só com a flag dele',
    async nome => {
      rota.name = nome;
      expect(await saiDaJornada(INSTAGRAM)).toBe(!instagram);
      expect(await saiDaJornada(PAGINA)).toBe(!facebook);
    }
  );

  it('o Pronto do Facebook leva ao Instagram com ou sem a jornada dele: a porta escolhe a tela', async () => {
    estado.caixas = [PAGINA];
    const wrapper = await montar(ProntoDaMeta, {
      caixa: PAGINA,
      quemAtende: 'Você',
    });
    const para = destino(wrapper.find('[data-se-quiser]'));
    expect(para).toEqual({
      name: 'settings_inboxes_page_channel',
      params: { accountId: '7', sub_page: 'instagram' },
    });
    expect(await abreANova(InstagramPorta)).toBe(instagram);
  });

  it('o Pronto do Instagram não sugere o Facebook', async () => {
    estado.caixas = [INSTAGRAM];
    const wrapper = await montar(ProntoDaMeta, {
      caixa: INSTAGRAM,
      quemAtende: 'Você',
    });
    expect(destino(wrapper.find('[data-se-quiser]')).name).toBe(
      'settings_inbox_show'
    );
  });
});
