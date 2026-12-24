import { flushPromises, mount } from '@vue/test-utils';
import { reactive, ref } from 'vue';
import { createI18n } from 'vue-i18n';
import ptBR from 'dashboard/i18n/locale/pt_BR/seusPosts.json';
import SeusPostPage from '../pages/SeusPostPage.vue';
import SeusPostsAPI from 'dashboard/api/seusPosts';
import { useAlert } from 'dashboard/composables';

// Seus posts F2 (#2305): o post e os comentários, com o que GET seus_posts/posts/:id manda. Dados sintéticos.
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/api/seusPosts', () => ({
  default: {
    getPost: vi.fn(),
    getComments: vi.fn(),
    reply: vi.fn(),
    privateReply: vi.fn(),
    releasePrivateReply: vi.fn(),
    hide: vi.fn(),
    removeComment: vi.fn(),
  },
}));
vi.mock('dashboard/api/channel/fbChannel', () => ({
  default: { reauthorizeFacebookPage: vi.fn() },
}));
vi.mock('dashboard/api/channel/instagramClient', () => ({
  default: { generateAuthorization: vi.fn() },
}));
vi.mock('dashboard/composables/useFacebookPageConnect', () => ({
  useFacebookPageConnect: () => ({
    preloadSdk: () => Promise.resolve(),
    login: vi.fn(),
  }),
}));
const granted = ref([]);
vi.mock('dashboard/composables/useCanManage', async () => {
  const { computed } = await import('vue');
  return {
    usePermissionGranted: key => computed(() => granted.value.includes(key)),
  };
});
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    isCloudFeatureEnabled: flag => flag === 'seus_posts_comentarios',
  }),
}));
// #4093: o aviso de liberar tem os testes dele (FaltaLiberarInstagram.spec.js); aqui, quando aparece e com o quê.
vi.mock(
  'dashboard/routes/dashboard/campaigns/metaAds/comentariosIa/FaltaLiberarInstagram.vue',
  () => ({
    default: {
      name: 'FaltaLiberarInstagram',
      props: [
        'caixaId',
        'perfil',
        'motivo',
        'volta',
        'conexao',
        'liberou',
        'dentro',
        'empilha',
        'recolhe',
      ],
      emits: ['pediu'],
      template: '<div data-aviso-de-liberar />',
    },
  })
);
const route = reactive({
  query: { perfil: 'instagram-1', dias: '30' },
  params: { accountId: 1, postId: '17900000000000001' },
});
const replace = vi.fn(({ query }) => {
  route.query = query;
});
vi.mock('vue-router', () => ({
  useRoute: () => route,
  useRouter: () => ({ push: vi.fn(), replace }),
}));

const UM_DIA = 24 * 60 * 60 * 1000;
const haDias = dias => new Date(Date.now() - dias * UM_DIA).toISOString();

const comentario = (id, extra = {}) => ({
  id,
  text: `Comentário ${id}`,
  created_time: haDias(1),
  author: { username: `pessoa.${id}` },
  replies: [],
  can_reply: true,
  can_hide: true,
  can_delete: true,
  can_reply_private: true,
  ...extra,
});

const lista = (comentarios, extra = {}) => ({
  status: 'ready',
  comments: comentarios,
  total: comentarios.length,
  next_cursor: null,
  ...extra,
});

const responder = (extra = {}, extraDoPost = {}) =>
  SeusPostsAPI.getPost.mockResolvedValue({
    data: {
      perfil: { id: 'instagram-1', network: 'instagram', inbox_id: 7 },
      status: 'ok',
      can_manage: true,
      post: {
        id: '17900000000000001',
        text: 'Promoção de outubro. Peças com 20% até domingo.',
        type: 'foto',
        image_url: null,
        permalink: 'https://www.instagram.com/p/exemplo',
        created_time: haDias(5),
        boosted: null,
        views: 1200,
        reach: 900,
        likes: 40,
        comments: 3,
        saved: 5,
        shares: 2,
        waiting: 50,
        waiting_more: true,
        ...extraDoPost,
      },
      normal: { views: 400 },
      comments: lista([
        comentario('1'),
        comentario('2', {
          replies: [
            { id: 'r', text: 'Oi!', author: { name: 'Loja', is_page: true } },
          ],
        }),
        comentario('3', { hidden: true }),
      ]),
      ...extra,
    },
  });

const montadas = [];
const montar = async () => {
  const wrapper = mount(SeusPostPage, {
    global: {
      plugins: [
        createI18n({
          legacy: false,
          locale: 'pt_BR',
          messages: { pt_BR: ptBR },
        }),
      ],
      stubs: {
        RouterLink: { props: ['to'], template: '<a><slot /></a>' },
        DropdownMenu: true,
      },
    },
  });
  montadas.push(wrapper);
  await flushPromises();
  return wrapper;
};

const linhas = wrapper =>
  wrapper
    .findAll('[data-seus-posts-comentario]')
    .map(linha => linha.attributes('data-seus-posts-comentario'));

describe('Seus posts: o post (#2305)', () => {
  afterEach(() => {
    montadas.splice(0).forEach(wrapper => wrapper.unmount());
  });

  beforeEach(() => {
    vi.clearAllMocks();
    // O jsdom não rola a página.
    Element.prototype.scrollIntoView = vi.fn();
    granted.value = ['integration_manage', 'inbox_manage'];
  });

  it('pede o post do perfil do endereço e mostra o nome, como foi e os números', async () => {
    responder();
    const wrapper = await montar();

    expect(SeusPostsAPI.getPost).toHaveBeenCalledWith({
      perfil: 'instagram-1',
      postId: '17900000000000001',
    });
    expect(wrapper.find('h1').text()).toBe('Promoção de outubro');
    expect(wrapper.find('[data-seus-posts-como-foi]').text()).toContain(
      '3 vezes mais'
    );
    expect(wrapper.find('[data-seus-posts-legenda]').text()).toContain(
      'Peças com 20% até domingo.'
    );
    expect(wrapper.find('[data-seus-posts-outros]').text()).toBe(
      '5 salvaram · 2 compartilharam'
    );
  });

  // #2522: post do Instagram impulsionado por aqui; os comentários do anúncio ficam no anúncio.
  describe('anúncio criado aqui a partir do post', () => {
    afterEach(() => {
      delete window.globalConfig;
    });

    it('com o anúncio e o CRM ligado: Teve anúncio, e o atalho leva aos comentários do anúncio', async () => {
      window.globalConfig = { CRM_KANBAN_ENABLED: 'true' };
      responder({ ads: [{ id: '903', name: 'Promoção' }] }, { boosted: true });
      const wrapper = await montar();

      const atalho = wrapper.findComponent('[data-seus-posts-ver-anuncio]');
      expect(atalho.props('to')).toEqual({
        name: 'campaigns_meta_ads_index',
        params: { accountId: 1 },
        query: { aba: 'resultado', anuncio: '903' },
      });
      expect(
        wrapper.find('[data-seus-posts-comentarios-do-anuncio]').text()
      ).toContain('Os comentários do anúncio ficam no anúncio');
      expect(wrapper.find('[data-seus-posts-como-foi]').text()).toContain(
        'Você impulsionou este post pela plataforma'
      );
      expect(wrapper.find('[data-seus-posts-lado]').text()).toBe(
        'Números só deste post.'
      );
    });

    // #2739: cada anúncio tem os próprios comentários; um atalho por anúncio, com o nome, o mais novo primeiro.
    it('post impulsionado mais de uma vez: um atalho por anúncio, com o nome e o dia (o ano só quando não é o atual)', async () => {
      window.globalConfig = { CRM_KANBAN_ENABLED: 'true' };
      const anoAtual = new Date().getFullYear();
      responder(
        {
          ads: [
            {
              id: '905',
              name: null,
              created_at: `${anoAtual}-11-03T12:00:00Z`,
            },
            {
              id: '904',
              name: 'Promoção',
              created_at: `${anoAtual}-10-20T12:00:00Z`,
            },
            { id: '903', name: 'Promoção', created_at: '2024-10-20T12:00:00Z' },
          ],
        },
        { boosted: true }
      );
      const wrapper = await montar();

      const atalhos = wrapper.findAllComponents(
        '[data-seus-posts-ver-anuncio]'
      );
      expect(atalhos.map(atalho => atalho.props('to').query.anuncio)).toEqual([
        '905',
        '904',
        '903',
      ]);
      // Sem nome, "Anúncio"; o ano só quando não é o atual.
      expect(atalhos.map(atalho => atalho.text())).toEqual([
        'Anúncio, criado em 3 de novembro',
        'Promoção, criado em 20 de outubro',
        'Promoção, criado em 20 de outubro de 2024',
      ]);
      expect(
        wrapper.find('[data-seus-posts-comentarios-do-anuncio]').text()
      ).toContain('Este post virou 3 anúncios');
    });

    // #2804: os comentários do anúncio entram no "esperando você"; o atalho diz quantos esperam em cada anúncio.
    it('o atalho diz quantos comentários esperam no anúncio; sem nenhum, não diz nada', async () => {
      window.globalConfig = { CRM_KANBAN_ENABLED: 'true' };
      responder({ ads: [{ id: '903', name: 'Promoção', waiting: 2 }] });
      let wrapper = await montar();
      expect(wrapper.find('[data-seus-posts-anuncio-esperando]').text()).toBe(
        '2 comentários esperando você'
      );

      responder({
        ads: [
          {
            id: '904',
            name: 'Promoção',
            waiting: 1,
            created_at: '2024-10-20T12:00:00Z',
          },
          {
            id: '903',
            name: 'Promoção',
            waiting: 0,
            created_at: '2024-10-19T12:00:00Z',
          },
        ],
      });
      wrapper = await montar();
      const esperando = wrapper.findAll('[data-seus-posts-anuncio-esperando]');
      expect(esperando.map(item => item.text())).toEqual([
        '1 comentário esperando você',
      ]);
    });

    it('sem o anúncio (quem não vê Anúncios da Meta) ou sem o CRM: nenhum atalho', async () => {
      window.globalConfig = { CRM_KANBAN_ENABLED: 'true' };
      responder();
      let wrapper = await montar();
      expect(
        wrapper.find('[data-seus-posts-comentarios-do-anuncio]').exists()
      ).toBe(false);

      window.globalConfig = { CRM_KANBAN_ENABLED: 'false' };
      responder({ ads: [{ id: '903', name: 'Promoção' }] });
      wrapper = await montar();
      expect(
        wrapper.find('[data-seus-posts-comentarios-do-anuncio]').exists()
      ).toBe(false);
    });
  });

  // #2522: um texto só. No Instagram (boosted nil, não se sabe), curtidas e comentários podem incluir anúncio, como no
  // cartão de Seus posts; só as vezes são sem anúncio.
  it('no Instagram, curtidas e comentários levam a marca "pode incluir anúncio" e o texto diz o mesmo', async () => {
    responder();
    const wrapper = await montar();

    const marcados = ['apareceu', 'pessoas', 'curtidas', 'comentarios'].filter(
      nome =>
        wrapper
          .find(
            `[data-seus-posts-numero="${nome}"] [data-seus-posts-marca-anuncio]`
          )
          .exists()
    );
    expect(marcados).toEqual(['pessoas', 'curtidas', 'comentarios']);
    const lado = wrapper.find('[data-seus-posts-lado]').text();
    expect(lado).toContain('curtidas, comentários');
    expect(lado).toContain('podem incluir anúncio');
    expect(lado).not.toContain('comentários são sem anúncio');
  });

  it('o herói conta quem espera e Ver quem espera filtra a lista', async () => {
    responder();
    const wrapper = await montar();

    expect(wrapper.find('[data-seus-posts-esperando-heroi]').text()).toContain(
      '50 ou mais comentários esperando você'
    );
    expect(linhas(wrapper)).toEqual(['1', '2', '3']);
    await wrapper.find('[data-seus-posts-ver-esperando]').trigger('click');
    expect(linhas(wrapper)).toEqual(['1']);
  });

  it('o filtro só mostra aba que tem comentário', async () => {
    responder();
    const wrapper = await montar();

    const abas = wrapper
      .findAll('[data-seus-posts-comentarios-filtro]')
      .map(aba => aba.attributes('data-seus-posts-comentarios-filtro'));
    expect(abas).toEqual(['all', 'esperando', 'escondido']);
  });

  it('responder vai à Meta, avisa e lê o post de novo (quem espera junto)', async () => {
    responder();
    SeusPostsAPI.reply.mockResolvedValue({ data: { id: 'novo' } });
    const wrapper = await montar();

    await wrapper
      .find('[data-seus-posts-comentario="1"] [data-seus-posts-acao]')
      .trigger('click');
    await wrapper
      .find('[data-seus-posts-comentario="1"] textarea')
      .setValue('Tem sim!');
    await wrapper
      .find('[data-seus-posts-comentario="1"] form')
      .trigger('submit');
    await flushPromises();

    expect(SeusPostsAPI.reply).toHaveBeenCalledWith({
      perfil: 'instagram-1',
      postId: '17900000000000001',
      commentId: '1',
      content: 'Tem sim!',
    });
    expect(useAlert).toHaveBeenCalledWith('Resposta publicada.');
    expect(SeusPostsAPI.getPost).toHaveBeenCalledTimes(2);
  });

  it('só a leitura mais nova vale ao trocar de post no meio', async () => {
    let primeira;
    SeusPostsAPI.getPost.mockImplementationOnce(
      () =>
        new Promise(resolve => {
          primeira = resolve;
        })
    );
    responder();
    const wrapper = await montar();
    route.params.postId = '17900000000000002';
    await flushPromises();
    primeira({
      data: { perfil: { network: 'instagram' }, status: 'unavailable' },
    });
    await flushPromises();

    expect(wrapper.find('[data-seus-posts-post-indisponivel]').exists()).toBe(
      false
    );
    expect(wrapper.find('h1').text()).toBe('Promoção de outubro');
    route.params.postId = '17900000000000001';
  });

  it('falha da Meta: avisa pelo código e o texto escrito fica', async () => {
    responder();
    SeusPostsAPI.reply.mockRejectedValue({
      response: { status: 422, data: { error: 'meta_refused' } },
    });
    const wrapper = await montar();

    await wrapper
      .find('[data-seus-posts-comentario="1"] [data-seus-posts-acao]')
      .trigger('click');
    await wrapper
      .find('[data-seus-posts-comentario="1"] textarea')
      .setValue('Tem sim!');
    await wrapper
      .find('[data-seus-posts-comentario="1"] form')
      .trigger('submit');
    await flushPromises();

    expect(useAlert).toHaveBeenCalledWith(
      'A Meta não deixou fazer isso neste comentário.'
    );
    expect(
      wrapper.find('[data-seus-posts-comentario="1"] textarea').element.value
    ).toBe('Tem sim!');
    expect(SeusPostsAPI.getPost).toHaveBeenCalledTimes(1);
  });

  it('o login venceu no meio: a resposta recusada mostra o aviso de entrar, não o de pedir (#4093)', async () => {
    responder();
    SeusPostsAPI.reply.mockRejectedValue({
      response: { status: 422, data: { error: 'needs_permission' } },
    });
    const wrapper = await montar();
    responder({
      comments: lista([], { status: 'needs_permission', reason: 'login' }),
    });

    await wrapper
      .find('[data-seus-posts-comentario="1"] [data-seus-posts-acao]')
      .trigger('click');
    await wrapper
      .find('[data-seus-posts-comentario="1"] textarea')
      .setValue('Tem sim!');
    await wrapper
      .find('[data-seus-posts-comentario="1"] form')
      .trigger('submit');
    await flushPromises();

    expect(
      wrapper.findComponent({ name: 'FaltaLiberarInstagram' }).props('motivo')
    ).toBe('login');
  });

  it('trocou de post enquanto o motivo era lido: a recusa não cai no post novo (#4093)', async () => {
    responder();
    SeusPostsAPI.reply.mockRejectedValue({
      response: { status: 422, data: { error: 'needs_permission' } },
    });
    const wrapper = await montar();
    let soltar;
    SeusPostsAPI.getPost.mockReturnValueOnce(
      new Promise((_, recusar) => {
        soltar = recusar;
      })
    );
    await wrapper
      .find('[data-seus-posts-comentario="1"] [data-seus-posts-acao]')
      .trigger('click');
    await wrapper
      .find('[data-seus-posts-comentario="1"] textarea')
      .setValue('Tem sim!');
    await wrapper
      .find('[data-seus-posts-comentario="1"] form')
      .trigger('submit');
    await flushPromises();

    route.params = { ...route.params, postId: '17900000000000002' };
    await flushPromises();
    soltar(new Error('rede'));
    await flushPromises();
    route.params = { ...route.params, postId: '17900000000000001' };

    expect(
      wrapper.findComponent({ name: 'FaltaLiberarInstagram' }).exists()
    ).toBe(false);
  });

  it('sem a permissão de comentários no Instagram: o aviso vem logo abaixo do topo, e a lista vazia sai', async () => {
    responder({
      comments: lista([], {
        status: 'needs_permission',
        reason: 'permission',
        total: null,
      }),
    });
    const wrapper = await montar();

    expect(
      wrapper.findComponent({ name: 'FaltaLiberarInstagram' }).props()
    ).toMatchObject({
      caixaId: 7,
      motivo: 'permission',
      volta: { purpose: 'post_comentarios', post_id: '17900000000000001' },
    });
    const html = wrapper.html();
    expect(html.indexOf('data-aviso-de-liberar')).toBeLessThan(
      html.indexOf('data-seus-posts-numeros')
    );
    expect(wrapper.find('[data-seus-posts-comentarios]').exists()).toBe(false);
    expect(wrapper.find('[data-seus-posts-numeros]').exists()).toBe(true);
  });

  it('login vencido: nem o post se lê, e o aviso de entrar fica no lugar dele', async () => {
    SeusPostsAPI.getPost.mockResolvedValue({
      data: {
        perfil: { id: 'instagram-1', network: 'instagram', inbox_id: 7 },
        status: 'needs_permission',
        reason: 'login',
        can_manage: true,
      },
    });
    const wrapper = await montar();

    expect(
      wrapper.findComponent({ name: 'FaltaLiberarInstagram' }).props('motivo')
    ).toBe('login');
    expect(wrapper.find('[data-seus-posts-post-sem-permissao]').exists()).toBe(
      false
    );
  });

  it('sem a permissão de comentários na Página: a lista vira o pedido para liberar', async () => {
    responder({
      perfil: { id: 'facebook-1', network: 'facebook', inbox_id: 7 },
      comments: lista([], { status: 'needs_permission', total: null }),
    });
    const wrapper = await montar();

    expect(
      wrapper.find('[data-seus-posts-comentarios-sem-permissao]').text()
    ).toContain('Libere os comentários');
    expect(wrapper.find('[data-seus-posts-numeros]').exists()).toBe(true);
  });

  it('Ver mais comentários junta a próxima página', async () => {
    responder({
      comments: lista([comentario('1')], { next_cursor: 'cursor-2' }),
    });
    SeusPostsAPI.getComments.mockResolvedValue({
      data: lista([comentario('9')], { total: null }),
    });
    const wrapper = await montar();

    await wrapper.find('[data-seus-posts-ver-mais]').trigger('click');
    await flushPromises();

    expect(SeusPostsAPI.getComments).toHaveBeenCalledWith({
      perfil: 'instagram-1',
      postId: '17900000000000001',
      after: 'cursor-2',
    });
    expect(linhas(wrapper)).toEqual(['1', '9']);
  });

  it.each([
    [403, '[data-seus-posts-post-sem-acesso]'],
    [404, '[data-seus-posts-post-sumiu]'],
    [500, '[data-seus-posts-post-erro]'],
  ])('erro %s mostra o estado certo', async (status, seletor) => {
    SeusPostsAPI.getPost.mockRejectedValue({ response: { status } });
    const wrapper = await montar();

    expect(wrapper.find(seletor).exists()).toBe(true);
  });

  it('a Meta não mandou os posts: diz e oferece tentar de novo', async () => {
    SeusPostsAPI.getPost.mockResolvedValue({
      data: {
        perfil: { id: 'instagram-1', network: 'instagram', inbox_id: 7 },
        status: 'unavailable',
        can_manage: true,
      },
    });
    const wrapper = await montar();

    expect(wrapper.find('[data-seus-posts-post-indisponivel]').exists()).toBe(
      true
    );
  });

  // #4039
  it('respondido um comentário da segunda página, ele continua à vista', async () => {
    responder({ comments: lista([comentario('1')], { next_cursor: 'c2' }) });
    SeusPostsAPI.getComments.mockResolvedValueOnce({
      data: lista([comentario('9')], { next_cursor: 'c3' }),
    });
    SeusPostsAPI.reply.mockResolvedValue({ data: {} });
    const wrapper = await montar();
    await wrapper.find('[data-seus-posts-ver-mais]').trigger('click');
    await flushPromises();
    const linha = () => wrapper.find('[data-seus-posts-comentario="9"]');

    SeusPostsAPI.getComments.mockResolvedValueOnce({
      data: lista(
        [
          comentario('9', {
            replies: [
              {
                id: 'r9',
                text: 'Aqui está!',
                author: { name: 'Loja', is_page: true },
              },
            ],
          }),
        ],
        { next_cursor: 'c3' }
      ),
    });
    await linha().find('[data-seus-posts-acao]').trigger('click');
    await linha().find('textarea').setValue('Aqui está!');
    await linha().find('form').trigger('submit');
    await flushPromises();

    expect(SeusPostsAPI.getComments).toHaveBeenCalledTimes(2);
    expect(linhas(wrapper)).toEqual(['1', '9']);
    expect(linha().text()).toContain('Aqui está!');
    expect(linha().find('textarea').exists()).toBe(false);
  });
});
