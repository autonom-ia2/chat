import { flushPromises, mount } from '@vue/test-utils';
import { reactive } from 'vue';
import { createI18n } from 'vue-i18n';
import seusPosts from 'dashboard/i18n/locale/pt_BR/seusPosts.json';
import agents from 'dashboard/i18n/locale/pt_BR/agents.json';
import SeusPostsPage from '../pages/SeusPostsPage.vue';
import CriarTipoDeAgente from '../../autonomia/agentes/components/criar/CriarTipoDeAgente.vue';
import SeusPostsAPI from 'dashboard/api/seusPosts';

// #3317: quem acabou de publicar acha o post na hora, em Seus posts e em "Qual post?" de Agentes. Dados sintéticos.
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/api/seusPosts', () => ({ default: { get: vi.fn() } }));
vi.mock('dashboard/api/agentesDoPost', () => ({
  default: { anuncios: vi.fn() },
}));
vi.mock('dashboard/composables/useCanManage', async () => {
  const { computed } = await import('vue');
  const pode = () => computed(() => true);
  return { usePermissionGranted: pode, useCanManage: pode };
});
vi.mock('dashboard/composables/store', async () => {
  const { computed } = await import('vue');
  return { useMapGetter: () => computed(() => undefined) };
});
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({ isCloudFeatureEnabled: () => false }),
}));
const route = reactive({ query: {}, params: { accountId: 1 } });
vi.mock('vue-router', () => ({
  useRoute: () => route,
  useRouter: () => ({
    push: vi.fn(),
    replace: ({ query }) => {
      route.query = query;
    },
  }),
}));

const post = id => ({
  id,
  text: `Post ${id}.`,
  created_time: new Date().toISOString(),
  comments: 0,
});
const PERFIS = [
  { id: 'instagram-1', network: 'instagram', name: '@studioacme' },
  { id: 'facebook-2', network: 'facebook', name: 'Studio Acme' },
];
const resposta = (ids, extra = {}) => ({
  data: {
    perfis: PERFIS,
    perfil: {
      id: 'instagram-1',
      network: 'instagram',
      status: 'ok',
      posts_status: 'ok',
      posts_recent: false,
      posts_stale: false,
      posts: ids.map(post),
      normal: {},
      ...extra,
    },
  },
});
const recente = ids => resposta(ids, { posts_recent: true });
const espera = () => {
  let resolver;
  const promessa = new Promise(resolve => {
    resolver = resolve;
  });
  return { promessa, resolver };
};

const montarTela = async tela => {
  const wrapper = mount(tela, {
    attachTo: document.body,
    global: {
      plugins: [
        createI18n({
          legacy: false,
          locale: 'pt_BR',
          messages: { pt_BR: { ...seusPosts, ...agents } },
        }),
      ],
      stubs: { ChoiceSelect: true, RouterLink: { template: '<a />' } },
    },
  });
  await flushPromises();
  return wrapper;
};

const TELAS = [
  ['Seus posts', SeusPostsPage, '[data-seus-posts-card]'],
  ['Qual post? de Agentes', CriarTipoDeAgente, '[data-criar-post]'],
];

describe.each(TELAS)(
  '#3317 · post recém-publicado em %s',
  (_, tela, cartao) => {
    let wrapper;
    const montar = async () => {
      wrapper = await montarTela(tela);
    };
    const no = seletor => document.body.querySelector(seletor);
    const quantos = () => document.body.querySelectorAll(cartao).length;
    const aviso = () => no('[data-atualizar-resultado]').textContent.trim();
    const tocar = async () => {
      no('[data-atualizar-posts]').click();
      await flushPromises();
    };

    beforeEach(() => {
      vi.resetAllMocks();
      route.query = {};
    });
    afterEach(() => wrapper.unmount());

    it('mostra a lista guardada e acha o post novo sozinha', async () => {
      const meta = espera();
      SeusPostsAPI.get
        .mockResolvedValueOnce(resposta(['a']))
        .mockReturnValueOnce(meta.promessa);
      await montar();

      expect(quantos()).toBe(1);
      expect(no('[data-atualizar-posts]').ariaBusy).toBe('true');
      expect(SeusPostsAPI.get).toHaveBeenLastCalledWith({
        perfil: 'instagram-1',
        days: 30,
        atualizar: true,
      });

      meta.resolver(recente(['novo', 'a']));
      await flushPromises();
      expect(quantos()).toBe(2);
      expect(aviso()).toBe('Achei 1 post novo.');
      expect(SeusPostsAPI.get).toHaveBeenCalledTimes(2);
    });

    it('lista que acabou de ser lida não procura de novo; sozinha e sem novidade, não diz nada', async () => {
      SeusPostsAPI.get.mockResolvedValueOnce(recente(['a']));
      await montar();
      expect(SeusPostsAPI.get).toHaveBeenCalledTimes(1);
      wrapper.unmount();

      SeusPostsAPI.get
        .mockResolvedValueOnce(resposta(['a']))
        .mockResolvedValueOnce(recente(['a']));
      await montar();
      expect(SeusPostsAPI.get).toHaveBeenCalledTimes(3);
      expect(aviso()).toBe('');
    });

    it('Atualizar procura de novo, uma vez por vez, e diz o que achou', async () => {
      const meta = espera();
      SeusPostsAPI.get
        .mockResolvedValueOnce(recente(['a']))
        .mockReturnValueOnce(meta.promessa)
        .mockResolvedValueOnce(recente(['c', 'b', 'a']));
      await montar();

      await tocar();
      await tocar();
      expect(aviso()).toBe('Procurando posts novos…');
      expect(SeusPostsAPI.get).toHaveBeenCalledTimes(2);
      meta.resolver(recente(['a']));
      await flushPromises();
      expect(aviso()).toContain('Nenhum post novo ainda.');

      await tocar();
      expect(quantos()).toBe(3);
      expect(aviso()).toBe('Achei 2 posts novos.');
    });

    it.each([
      [
        'a Meta não respondeu',
        () => Promise.resolve(resposta(['a'], { posts_stale: true })),
      ],
      [
        'outra busca está em andamento',
        () => Promise.resolve(resposta(['a', 'b'])),
      ],
      [
        'o perfil não abriu',
        () =>
          Promise.resolve(
            resposta([], {
              status: 'unavailable',
              posts_status: undefined,
              posts: undefined,
            })
          ),
      ],
      ['a rede caiu', () => Promise.reject(new Error('Network Error'))],
    ])('%s: a lista continua, com o aviso', async (_motivo, falha) => {
      SeusPostsAPI.get
        .mockResolvedValueOnce(recente(['a', 'b']))
        .mockImplementationOnce(falha);
      await montar();
      await tocar();

      expect(quantos()).toBe(2);
      expect(aviso()).toContain('Não consegui procurar posts novos agora.');
      expect(no('[data-atualizar-posts]').ariaBusy).toBeNull();
    });

    it('sem nenhum post no período, o botão continua lá', async () => {
      SeusPostsAPI.get
        .mockResolvedValueOnce(recente([]))
        .mockResolvedValueOnce(recente(['novo']));
      await montar();
      expect(quantos()).toBe(0);

      await tocar();
      expect(quantos()).toBe(1);
    });
  }
);

describe('#3317 · "Qual post?" de Agentes', () => {
  beforeEach(() => vi.resetAllMocks());

  it('trocar de perfil no meio da procura não mistura as listas', async () => {
    const meta = espera();
    SeusPostsAPI.get
      .mockResolvedValueOnce(resposta(['a']))
      .mockReturnValueOnce(meta.promessa)
      .mockResolvedValueOnce(
        resposta(['pagina'], {
          id: 'facebook-2',
          network: 'facebook',
          posts_recent: true,
        })
      );
    const wrapper = await montarTela(CriarTipoDeAgente);
    document.body.querySelector('[data-criar-perfil="facebook-2"]').click();
    await flushPromises();
    meta.resolver(recente(['novo', 'a']));
    await flushPromises();

    const ids = [...document.body.querySelectorAll('[data-criar-post]')].map(
      item => item.dataset.criarPost
    );
    expect(ids).toEqual(['pagina']);
    wrapper.unmount();
  });

  it('a resposta atrasada de um perfil não troca a lista do escolhido depois', async () => {
    const pagina = espera();
    SeusPostsAPI.get
      .mockResolvedValueOnce(recente(['a']))
      .mockReturnValueOnce(pagina.promessa)
      .mockResolvedValueOnce(recente(['a']));
    const wrapper = await montarTela(CriarTipoDeAgente);
    document.body.querySelector('[data-criar-perfil="facebook-2"]').click();
    document.body.querySelector('[data-criar-perfil="instagram-1"]').click();
    await flushPromises();
    pagina.resolver(recente(['pagina']));
    await flushPromises();

    expect(document.body.querySelector('[data-criar-post="a"]')).not.toBeNull();
    expect(
      document.body.querySelector('[data-criar-post="pagina"]')
    ).toBeNull();
    wrapper.unmount();
  });

  it('perfil sem permissão diz onde liberar, sem o botão que não resolveria', async () => {
    SeusPostsAPI.get.mockResolvedValueOnce(
      resposta([], { posts_status: 'needs_permission' })
    );
    const wrapper = await montarTela(CriarTipoDeAgente);

    expect(
      document.body.querySelector('[data-criar-sem-leitura]').textContent
    ).toContain('Falta liberar o acesso a este perfil.');
    expect(document.body.querySelector('[data-atualizar-posts]')).toBeNull();
    wrapper.unmount();
  });

  it('a lista que não abriu tenta de novo pelo botão', async () => {
    SeusPostsAPI.get
      .mockRejectedValueOnce(new Error('Network Error'))
      .mockResolvedValueOnce(recente(['a']));
    const wrapper = await montarTela(CriarTipoDeAgente);
    document.body.querySelector('[data-atualizar-posts]').click();
    await flushPromises();

    expect(document.body.querySelectorAll('[data-criar-post]')).toHaveLength(1);
    wrapper.unmount();
  });
});
