import { config, flushPromises, mount } from '@vue/test-utils';
import { createI18n } from 'vue-i18n';
import ConectarAnuncios from '../semLogin/ConectarAnuncios.vue';
import en from 'dashboard/i18n/locale/en/crm.json';
import ptBR from 'dashboard/i18n/locale/pt_BR/crm.json';
import CrmMetaAdsConnectionAPI from 'dashboard/api/crmMetaAdsConnection';
import instagramClient from 'dashboard/api/channel/instagramClient';
import { recursosDoLogin } from '../semLogin/loginUnicoRecursos';

// Login único (#2338, flag anuncios_login_unico): depois da conta, o passo "Confira a Página" liga a Página vinda do
// mesmo login (sem o segundo login), e o pronto diz o que já funciona. O Instagram fica num toque à parte.
const facebook = vi.hoisted(() => ({
  connect: vi.fn(),
  preload: vi.fn(() => Promise.resolve()),
}));
const router = vi.hoisted(() => ({ push: vi.fn() }));
// #2406: as flags ligadas na conta; instagram_login_unico entra só nos testes do Instagram pela Página.
const flags = vi.hoisted(() => new Set(['anuncios_login_unico']));

vi.mock('dashboard/api/crmMetaAdsConnection', () => ({
  default: {
    adAccounts: vi.fn(),
    pixels: vi.fn(),
    select: vi.fn(),
    updateDestinations: vi.fn(),
    sitePages: vi.fn(),
    loginPages: vi.fn(),
    linkPage: vi.fn(),
    linkInstagram: vi.fn(),
  },
}));
vi.mock('dashboard/api/channel/instagramClient', () => ({
  default: { generateAuthorization: vi.fn() },
}));
vi.mock('../comentariosIa/FaltaLiberarInstagram.vue', () => ({
  default: {
    name: 'FaltaLiberarInstagram',
    props: ['perfil', 'volta'],
    emits: ['pediu'],
    template: '<div data-aviso-de-liberar />',
  },
}));
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    isCloudFeatureEnabled: flag => flags.has(flag),
  }),
}));
vi.mock('vue-router', () => ({
  useRoute: () => ({ params: { accountId: '7' } }),
  useRouter: () => router,
}));
vi.mock('dashboard/composables/useCanManage', async () => {
  const { computed } = await import('vue');
  return { usePermissionGranted: () => computed(() => false) };
});
vi.mock('../useMetaAdsFacebookLogin', async () => {
  const { ref } = await import('vue');
  return {
    useMetaAdsFacebookLogin: () => ({
      isConnecting: ref(false),
      preload: facebook.preload,
      connect: facebook.connect,
    }),
  };
});

const CONNECTION = {
  facebook_login: { available: true, app_id: '1', configuration_id: '2' },
  partner: { business_id: '1455428945005668', business_name: 'Autonom.ia' },
  destinations: { whatsapp: false, site: false },
};
const ACCOUNT = {
  id: 'act_1',
  name: 'Loja Exemplo',
  currency: 'BRL',
  ready: true,
};
const LOJA = {
  id: '104',
  name: 'Loja Exemplo',
  category: 'Loja de roupas',
  followers: 12940,
  instagram: { username: 'lojaexemplo', followers: 4820 },
  linked: false,
};
const BLOG = {
  id: '105',
  name: 'Blog',
  category: 'Blog pessoal',
  followers: 860,
  instagram: null,
  linked: false,
};

const refused = error => ({ response: { status: 422, data: { error } } });
const pagesReply = (pages, declined = [], granted = []) =>
  CrmMetaAdsConnectionAPI.loginPages.mockResolvedValue({
    data: {
      pages,
      declined_permissions: declined,
      granted_permissions: granted,
    },
  });

const mountConnect = async () => {
  const wrapper = mount(ConectarAnuncios, {
    props: { connection: CONNECTION },
    global: {
      stubs: {
        Spinner: true,
        MetaTelaGuia: true,
        MetaAdsDestinationsStep: {
          name: 'MetaAdsDestinationsStep',
          props: ['destinations', 'headingLevel'],
          emits: ['saved', 'failed'],
          template: '<div data-destino-stub />',
        },
        MetaAdsSiteLinkDialog: { template: '<div />' },
      },
    },
  });
  await flushPromises();
  return wrapper;
};

const toPageStep = async wrapper => {
  await wrapper.find('[data-conectar-facebook]').trigger('click');
  await flushPromises();
  await wrapper.find('[data-conectar-conectar]').trigger('click');
  await flushPromises();
};

const saveDestination = async wrapper => {
  wrapper.findComponent({ name: 'MetaAdsDestinationsStep' }).vm.$emit('saved', {
    destinations: { whatsapp: true, site: false },
    site_pages_count: 0,
  });
  await flushPromises();
};

describe('Anúncios · login único (#2338)', () => {
  const globalPlugins = config.global.plugins;
  beforeAll(() => {
    config.global.plugins = [
      createI18n({
        legacy: false,
        locale: 'pt_BR',
        messages: { en, pt_BR: ptBR },
      }),
    ];
  });
  afterAll(() => {
    config.global.plugins = globalPlugins;
  });
  beforeEach(() => {
    vi.clearAllMocks();
    flags.clear();
    flags.add('anuncios_login_unico');
    facebook.connect.mockResolvedValue({ ok: true });
    CrmMetaAdsConnectionAPI.adAccounts.mockResolvedValue({
      data: { ad_accounts: [ACCOUNT] },
    });
    CrmMetaAdsConnectionAPI.pixels.mockResolvedValue({ data: { pixels: [] } });
    CrmMetaAdsConnectionAPI.select.mockResolvedValue({ data: {} });
    CrmMetaAdsConnectionAPI.updateDestinations.mockResolvedValue({ data: {} });
    CrmMetaAdsConnectionAPI.linkPage.mockResolvedValue({
      data: { inbox_id: 9 },
    });
  });

  it('shows five steps and does not promise read-only before signing in', async () => {
    const wrapper = await mountConnect();

    const steps = wrapper.findAll('[data-conectar-como] li');
    expect(steps.map(step => step.text())).toEqual([
      '1Entre com o Facebook',
      '2Confirme a sua conta',
      '3Confira a Página',
      '4Escolha o destino',
      '5Veja seus gastos',
    ]);
    expect(wrapper.text()).toContain('Nada é publicado sem você mandar');
    expect(wrapper.text()).not.toContain('Só vemos os números');
  });

  it('one Page: confirms it, links it without a second login and goes on to the destination', async () => {
    pagesReply([LOJA]);
    const wrapper = await mountConnect();
    await toPageStep(wrapper);

    expect(wrapper.attributes('data-screen')).toBe('page');
    expect(wrapper.find('[data-conectar-pagina]').text()).toContain(
      'Loja Exemplo'
    );
    expect(
      wrapper.find('[data-conectar-faixa] [aria-current="step"]').text()
    ).toContain('Confira a Página');
    expect(wrapper.find('[data-conectar-voltar]').exists()).toBe(false);

    await wrapper.find('[data-conectar-pagina-sim]').trigger('click');
    await flushPromises();

    expect(CrmMetaAdsConnectionAPI.linkPage).toHaveBeenCalledWith('104');
    expect(wrapper.attributes('data-screen')).toBe('destino');
  });

  it('a Page that could not be linked keeps the person on the step with the reason', async () => {
    pagesReply([LOJA]);
    CrmMetaAdsConnectionAPI.linkPage.mockRejectedValue({
      response: { data: { error: 'page_not_granted' } },
    });
    const wrapper = await mountConnect();
    await toPageStep(wrapper);
    await wrapper.find('[data-conectar-pagina-sim]').trigger('click');
    await flushPromises();

    expect(wrapper.attributes('data-screen')).toBe('page');
    expect(wrapper.find('[data-conectar-pagina-erro]').text()).toContain(
      'O Facebook não liberou esta Página'
    );
  });

  it('a Page whose inbox would lose its messages keeps the inbox and asks to sign in again', async () => {
    pagesReply([{ ...LOJA, linked: true }]);
    CrmMetaAdsConnectionAPI.linkPage.mockRejectedValue({
      response: { status: 422, data: { error: 'missing_permissions' } },
    });
    const wrapper = await mountConnect();
    await toPageStep(wrapper);
    await wrapper.find('[data-conectar-pagina-sim]').trigger('click');
    await flushPromises();

    expect(wrapper.attributes('data-screen')).toBe('page');
    expect(wrapper.find('[data-conectar-pagina-erro]').text()).toContain(
      'Faltou permitir'
    );
    facebook.connect.mockClear();
    await wrapper.find('[data-conectar-pagina-permitir]').trigger('click');
    await flushPromises();
    expect(facebook.connect).toHaveBeenCalled();
  });

  it('inbox limit of the plan says so, instead of asking to try again later', async () => {
    pagesReply([LOJA]);
    CrmMetaAdsConnectionAPI.linkPage.mockRejectedValue({
      response: { status: 402, data: { message: 'Account limit exceeded' } },
    });
    const wrapper = await mountConnect();
    await toPageStep(wrapper);
    await wrapper.find('[data-conectar-pagina-sim]').trigger('click');
    await flushPromises();

    expect(wrapper.find('[data-conectar-pagina-erro]').text()).toContain(
      'limite de caixas de entrada'
    );
  });

  it('more than one Page: asks which one and links only that one', async () => {
    pagesReply([LOJA, BLOG]);
    const wrapper = await mountConnect();
    await toPageStep(wrapper);

    expect(wrapper.attributes('data-screen')).toBe('pageChoose');
    expect(
      wrapper.find('[data-conectar-pagina-continuar]').attributes('disabled')
    ).toBeDefined();
    wrapper
      .findComponent('[data-conectar-pagina-escolha]')
      .vm.$emit('update:modelValue', '105');
    await flushPromises();
    await wrapper.find('[data-conectar-pagina-continuar]').trigger('click');
    await flushPromises();

    expect(CrmMetaAdsConnectionAPI.linkPage).toHaveBeenCalledWith('105');
    expect(wrapper.attributes('data-screen')).toBe('destino');
  });

  it('no Page checked: offers to sign in again, or to go on without a Page', async () => {
    pagesReply([]);
    const wrapper = await mountConnect();
    await toPageStep(wrapper);

    expect(wrapper.attributes('data-screen')).toBe('pageNone');
    expect(wrapper.text()).toContain('Faltou marcar a sua Página');

    await wrapper.find('[data-conectar-sem-pagina]').trigger('click');
    await flushPromises();
    expect(CrmMetaAdsConnectionAPI.linkPage).not.toHaveBeenCalled();
    expect(wrapper.attributes('data-screen')).toBe('destino');

    await saveDestination(wrapper);
    await wrapper.find('[data-conectar-funciona-abrir]').trigger('click');
    const missing = wrapper.find('[data-recurso="CREATE"]');
    expect(missing.attributes('data-falta')).toBe('PAGE');
  });

  it('done lists what works and sends Instagram to its own tap', async () => {
    pagesReply([LOJA], ['read_insights']);
    const wrapper = await mountConnect();
    await toPageStep(wrapper);
    await wrapper.find('[data-conectar-pagina-sim]').trigger('click');
    await flushPromises();
    await saveDestination(wrapper);

    expect(wrapper.attributes('data-screen')).toBe('done');
    // A lista vem recolhida, com a conta do que já funciona.
    expect(wrapper.find('[data-recurso]').exists()).toBe(false);
    expect(wrapper.find('[data-conectar-funciona-quantos]').text()).toBe(
      '5 de 8'
    );
    await wrapper.find('[data-conectar-funciona-abrir]').trigger('click');
    const falta = chave =>
      wrapper.find(`[data-recurso="${chave}"]`).attributes('data-falta');
    expect(falta('SPEND')).toBeUndefined();
    expect(falta('COMMENTS_FACEBOOK')).toBeUndefined();
    expect(falta('POSTS')).toBe('PERMISSION');
    expect(falta('MESSAGES_INSTAGRAM')).toBe('INSTAGRAM_TAP');
    // Um passo por vez: primeiro ligar o Instagram, depois permitir o que faltou.
    expect(wrapper.find('[data-conectar-faltou-permitir]').exists()).toBe(
      false
    );

    await wrapper.find('[data-conectar-instagram-ligar]').trigger('click');
    expect(router.push).toHaveBeenCalledWith(
      expect.stringContaining('accounts/7/settings/inboxes/new/instagram')
    );
  });

  const TUDO = [
    'ads_read',
    'ads_management',
    'pages_manage_engagement',
    'pages_messaging',
    'leads_retrieval',
    'read_insights',
    'instagram_manage_messages',
  ];
  const COMENTARIOS = 'instagram_manage_comments';
  const toDone = async ({
    page = LOJA,
    declined = [],
    granted = TUDO,
  } = {}) => {
    pagesReply([page], declined, granted);
    const wrapper = await mountConnect();
    await toPageStep(wrapper);
    await wrapper.find('[data-conectar-pagina-sim]').trigger('click');
    await flushPromises();
    await saveDestination(wrapper);
    return wrapper;
  };
  const tocarEmLigar = async wrapper => {
    await wrapper.find('[data-conectar-instagram-ligar]').trigger('click');
    await flushPromises();
  };
  const titulo = wrapper => wrapper.find('[data-conectar-titulo]').text();
  const texto = wrapper => wrapper.find('[data-conectar-pronto-texto]').text();
  const verPainel = wrapper => wrapper.find('[data-conectar-ver-painel]');
  const pedido = wrapper =>
    wrapper.findComponent({ name: 'FaltaLiberarInstagram' });

  // #2406: com a flag do Instagram, o toque liga o Instagram da Página aqui mesmo, com o mesmo login.
  describe('Instagram by the Page (#2406, #4093)', () => {
    const assign = vi.fn();
    beforeEach(() => {
      flags.add('instagram_login_unico');
      CrmMetaAdsConnectionAPI.linkInstagram.mockResolvedValue({
        data: { inbox_id: 11, name: 'lojaexemplo' },
      });
      vi.stubGlobal('location', { ...window.location, assign });
    });
    afterEach(() => vi.unstubAllGlobals());

    it('links Instagram here; without the comments permission, the next step is the request, not another login', async () => {
      const wrapper = await toDone();
      expect(titulo(wrapper)).toBe('Anúncios conectados!');
      expect(wrapper.find('[data-conectar-ligar-instagram]').text()).toContain(
        'Ligue, e as mensagens do @lojaexemplo chegam aqui.'
      );
      expect(pedido(wrapper).exists()).toBe(false);
      expect(verPainel(wrapper).text()).toBe('Agora não, ver meu painel');

      await tocarEmLigar(wrapper);

      expect(CrmMetaAdsConnectionAPI.linkInstagram).toHaveBeenCalledWith('104');
      expect(router.push).not.toHaveBeenCalled();
      expect(titulo(wrapper)).toBe('Instagram ligado!');
      expect(texto(wrapper)).toBe(
        'As mensagens do @lojaexemplo já chegam aqui.'
      );
      expect(wrapper.find('[data-conectar-ligar-instagram]').exists()).toBe(
        false
      );
      expect(pedido(wrapper).props('perfil')).toBe('lojaexemplo');
      expect(verPainel(wrapper).text()).toBe('Agora não, ver meu painel');

      pedido(wrapper).vm.$emit('pediu');
      await flushPromises();
      expect(verPainel(wrapper).text()).toBe('Ver meu painel');

      await wrapper.find('[data-conectar-funciona-abrir]').trigger('click');
      expect(
        wrapper
          .find('[data-recurso="COMMENTS_INSTAGRAM"]')
          .attributes('data-falta')
      ).toBe('RELEASE');
    });

    it('with the comments permission, everything works and the panel is the only button', async () => {
      const wrapper = await toDone({ granted: [...TUDO, COMENTARIOS] });
      await tocarEmLigar(wrapper);

      expect(texto(wrapper)).toBe(
        'As mensagens e os comentários do @lojaexemplo chegam aqui.'
      );
      expect(pedido(wrapper).exists()).toBe(false);
      expect(verPainel(wrapper).text()).toBe('Ver meu painel');
      expect(wrapper.find('[data-conectar-funciona-quantos]').text()).toBe(
        '8 de 8'
      );
    });

    it('comments left unticked: allowing them comes after Instagram is linked', async () => {
      const wrapper = await toDone({ declined: [COMENTARIOS] });
      await tocarEmLigar(wrapper);

      expect(wrapper.find('[data-conectar-faltou-permitir]').exists()).toBe(
        true
      );
      expect(pedido(wrapper).exists()).toBe(false);
      facebook.connect.mockClear();
      await wrapper.find('[data-conectar-entrar-de-novo]').trigger('click');
      expect(facebook.connect).toHaveBeenCalled();
    });

    it('the Facebook login did not bring Instagram: goes straight to the Instagram login', async () => {
      CrmMetaAdsConnectionAPI.linkInstagram.mockRejectedValue(
        refused('missing_permissions')
      );
      instagramClient.generateAuthorization.mockResolvedValue({
        data: { url: 'https://instagram.example/login' },
      });
      const wrapper = await toDone();
      await tocarEmLigar(wrapper);

      expect(assign).toHaveBeenCalledWith('https://instagram.example/login');
      expect(wrapper.find('[data-conectar-ligar-instagram]').text()).toContain(
        'Abrindo o Instagram…'
      );
      expect(wrapper.find('[data-conectar-instagram-erro]').exists()).toBe(
        false
      );
    });

    it('the Instagram login did not open: try again, and the second time opens the connect screen', async () => {
      CrmMetaAdsConnectionAPI.linkInstagram.mockRejectedValue(
        refused('missing_permissions')
      );
      instagramClient.generateAuthorization.mockRejectedValue(
        new Error('rede')
      );
      const wrapper = await toDone();
      await tocarEmLigar(wrapper);

      expect(wrapper.find('[data-conectar-ligar-instagram]').text()).toContain(
        'O Instagram não abriu'
      );
      expect(router.push).not.toHaveBeenCalled();

      await tocarEmLigar(wrapper);
      expect(CrmMetaAdsConnectionAPI.linkInstagram).toHaveBeenCalledTimes(1);
      expect(router.push).toHaveBeenCalledWith(
        expect.stringContaining('accounts/7/settings/inboxes/new/instagram')
      );
    });

    it('another refusal says why, and the tap stays', async () => {
      CrmMetaAdsConnectionAPI.linkInstagram.mockRejectedValue(
        refused('no_instagram')
      );
      const wrapper = await toDone();
      await tocarEmLigar(wrapper);

      expect(wrapper.find('[data-conectar-instagram-erro]').text()).toContain(
        'Esta Página não tem Instagram ligado no Facebook.'
      );
      expect(wrapper.find('[data-conectar-instagram-ligar]').exists()).toBe(
        true
      );
    });

    it('Instagram already arrives by its own login: nothing to link and nothing to ask', async () => {
      const wrapper = await toDone({
        page: {
          ...LOJA,
          instagram: { ...LOJA.instagram, linked_by_instagram: true },
        },
      });

      expect(wrapper.find('[data-conectar-ligar-instagram]').exists()).toBe(
        false
      );
      expect(pedido(wrapper).exists()).toBe(false);
      expect(verPainel(wrapper).text()).toBe('Ver meu painel');
      expect(wrapper.find('[data-conectar-funciona-quantos]').text()).toBe(
        '7 de 7'
      );
    });
  });
});

describe('recursosDoLogin', () => {
  it('without a Page, every Page feature says the Page is missing', () => {
    const faltas = recursosDoLogin({ page: null }).map(item => item.falta);
    expect(faltas).toEqual([
      null,
      'PAGE',
      'PAGE',
      'PAGE',
      'PAGE',
      'PAGE',
      'PAGE',
      'PAGE',
    ]);
  });

  it('leaves out what the login did not ask for, keeps Instagram and flags what was unticked', () => {
    const page = { id: '1', instagram: { username: 'loja' } };
    const itens = recursosDoLogin({
      page,
      granted: ['ads_read', 'ads_management', 'pages_manage_engagement'],
      declined: ['read_insights'],
    });
    expect(itens).toEqual([
      { chave: 'SPEND', falta: null },
      { chave: 'CREATE', falta: null },
      { chave: 'COMMENTS_FACEBOOK', falta: null },
      { chave: 'POSTS', falta: 'PERMISSION' },
      { chave: 'COMMENTS_INSTAGRAM', falta: 'INSTAGRAM_TAP' },
      { chave: 'MESSAGES_INSTAGRAM', falta: 'INSTAGRAM_TAP' },
    ]);
  });

  it('Instagram by the Page: already linked counts like the Page features', () => {
    const page = { id: '1', instagram: { username: 'loja', linked: true } };
    const instagram = recursosDoLogin({
      page,
      declined: ['instagram_manage_comments'],
      pelaPagina: true,
    }).filter(item => item.chave.endsWith('INSTAGRAM'));
    expect(instagram).toEqual([
      { chave: 'COMMENTS_INSTAGRAM', falta: 'PERMISSION' },
      { chave: 'MESSAGES_INSTAGRAM', falta: null },
    ]);
    const pedida = recursosDoLogin({
      page,
      granted: ['ads_read', 'instagram_manage_messages'],
      pelaPagina: true,
    }).filter(item => item.chave.endsWith('INSTAGRAM'));
    expect(pedida).toEqual([
      { chave: 'COMMENTS_INSTAGRAM', falta: 'RELEASE' },
      { chave: 'MESSAGES_INSTAGRAM', falta: null },
    ]);
    const semFlag = recursosDoLogin({ page }).filter(item =>
      item.chave.endsWith('INSTAGRAM')
    );
    expect(semFlag.map(item => item.falta)).toEqual([
      'INSTAGRAM_TAP',
      'INSTAGRAM_TAP',
    ]);
  });

  it('says nothing about the Instagram comments when it cannot know (#4093)', () => {
    const chaves = instagram =>
      recursosDoLogin({
        page: { id: '1', instagram: { username: 'loja', ...instagram } },
        pelaPagina: true,
      })
        .filter(item => item.chave.endsWith('INSTAGRAM'))
        .map(item => item.chave);
    // A Meta não respondeu a lista de permissões; e o Instagram que chega pelo login dele.
    expect(chaves({ linked: true })).toEqual(['MESSAGES_INSTAGRAM']);
    expect(chaves({ linked_by_instagram: true })).toEqual([
      'MESSAGES_INSTAGRAM',
    ]);
  });

  it('a Page without Instagram says Instagram is missing, not a tap away', () => {
    const page = { id: '1', instagram: null };
    const instagram = recursosDoLogin({ page }).filter(item =>
      item.chave.endsWith('INSTAGRAM')
    );
    expect(instagram.map(item => item.falta)).toEqual([
      'INSTAGRAM',
      'INSTAGRAM',
    ]);
  });
});
