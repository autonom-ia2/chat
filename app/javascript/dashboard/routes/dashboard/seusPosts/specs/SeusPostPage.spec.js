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
const route = reactive({
  query: { perfil: 'instagram-1', dias: '30' },
  params: { accountId: 1, postId: '17900000000000001' },
});
const push = vi.fn();
vi.mock('vue-router', () => ({
  useRoute: () => route,
  useRouter: () => ({ push }),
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

  it('sem a permissão de comentários: a lista vira o pedido para liberar', async () => {
    responder({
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

  // #4039: o "Responder no post" de "Esperando você" cai no comentário da pessoa.
  describe('veio procurar um comentário', () => {
    beforeEach(() => {
      Element.prototype.scrollIntoView = vi.fn();
      route.query = {
        perfil: 'instagram-1',
        dias: '30',
        comentario: '9',
        responder: '1',
      };
    });
    afterEach(() => {
      route.query = { perfil: 'instagram-1', dias: '30' };
    });
    const comCursor = () =>
      responder({ comments: lista([comentario('1')], { next_cursor: 'c2' }) });

    it('lê mais páginas até achar, põe em destaque e abre a caixa de resposta', async () => {
      comCursor();
      SeusPostsAPI.getComments.mockResolvedValue({
        data: lista([comentario('9')], { next_cursor: 'c3' }),
      });
      const wrapper = await montar();

      expect(SeusPostsAPI.getComments).toHaveBeenCalledTimes(1);
      const linha = wrapper.find('[data-seus-posts-comentario="9"]');
      expect(linha.attributes('data-destaque')).toBe('true');
      expect(linha.find('textarea').exists()).toBe(true);
      // Até o aviso, enquanto procura, e depois até o comentário.
      expect(Element.prototype.scrollIntoView.mock.contexts).toEqual([
        wrapper.find('[data-ia-find]').element,
        linha.element,
      ]);
      await wrapper.find('[data-ia-find-back]').trigger('click');
      expect(push).toHaveBeenLastCalledWith({
        name: 'seus_posts_cuidar',
        params: { accountId: 1, postId: '17900000000000001' },
        query: { perfil: 'instagram-1', dias: '30' },
      });
    });

    it('empurrado para a página seguinte por comentários novos, continua à vista depois de responder', async () => {
      responder({ comments: lista([comentario('9')]) });
      SeusPostsAPI.reply.mockResolvedValue({ data: {} });
      const wrapper = await montar();

      comCursor();
      SeusPostsAPI.getComments.mockResolvedValue({
        data: lista([comentario('9')]),
      });
      await wrapper.find('[data-destaque] textarea').setValue('Aqui está!');
      await wrapper.find('[data-destaque] form').trigger('submit');
      await flushPromises();

      expect(SeusPostsAPI.getComments).toHaveBeenCalledTimes(1);
      expect(
        wrapper.find('[data-destaque]').attributes('data-seus-posts-comentario')
      ).toBe('9');

      // Depois de "Ver todos", a próxima ação não tira da tela a página que a releitura trouxe.
      await wrapper.find('[data-ia-find-all]').trigger('click');
      await flushPromises();
      wrapper
        .findComponent({ name: 'ComentarioLinha' })
        .vm.$emit('responder', { texto: 'Oi!' });
      await flushPromises();
      expect(SeusPostsAPI.getComments).toHaveBeenCalledTimes(2);
      expect(wrapper.find('[data-seus-posts-comentario="9"]').exists()).toBe(
        true
      );
    });

    it('sem a confirmação da Meta no privado, o próximo passo é conferir, não voltar', async () => {
      responder({
        comments: lista([
          comentario('9', { private_reply: { confirmed: false } }),
        ]),
      });
      const wrapper = await montar();

      expect(
        wrapper.findComponent({ name: 'AvisoDoComentario' }).props('resolvido')
      ).toBe(false);
    });

    it('mostra só o comentário procurado, até a pessoa pedir todos', async () => {
      route.query = { ...route.query, comentario: '1' };
      responder();
      const wrapper = await montar();
      const escondido = seletor =>
        Boolean(
          wrapper.find(seletor).element.closest('[style*="display: none"]')
        );

      expect(escondido('[data-seus-posts-comentario="1"]')).toBe(false);
      expect(escondido('[data-seus-posts-comentario="2"]')).toBe(true);
      expect(escondido('[data-seus-posts-numeros]')).toBe(true);
      await wrapper.find('textarea').setValue('Aqui está!');
      await wrapper.find('[data-ia-find-all]').trigger('click');
      await flushPromises();

      expect(escondido('[data-seus-posts-comentario="2"]')).toBe(false);
      expect(escondido('[data-seus-posts-numeros]')).toBe(false);
      expect(wrapper.find('[data-destaque]').exists()).toBe(false);
      expect(wrapper.find('textarea').element.value).toBe('Aqui está!');
    });

    it('sem pedir para responder, só destaca', async () => {
      route.query = { ...route.query, comentario: '1', responder: undefined };
      responder();
      const wrapper = await montar();

      const linha = wrapper.find('[data-destaque]');
      expect(linha.attributes('data-seus-posts-comentario')).toBe('1');
      expect(linha.find('textarea').exists()).toBe(false);
    });

    it('já respondido: destaca, sem abrir a caixa', async () => {
      route.query = { ...route.query, comentario: '2' };
      responder();
      const wrapper = await montar();

      expect(wrapper.find('[data-destaque] textarea').exists()).toBe(false);
    });

    it('leu tudo e não achou: diz que pode ter sido apagado', async () => {
      responder();
      const wrapper = await montar();

      expect(wrapper.find('[data-ia-find]').attributes('data-fase')).toBe(
        'sumiu'
      );
      expect(Element.prototype.scrollIntoView).toHaveBeenCalledTimes(1);
      expect(wrapper.find('[data-destaque]').exists()).toBe(false);
    });

    it('enquanto procura, a página já está no aviso, sem tomar o foco', async () => {
      comCursor();
      SeusPostsAPI.getComments.mockReturnValue(new Promise(() => {}));
      const wrapper = await montar();

      const aviso = wrapper.find('[data-ia-find]');
      expect(aviso.attributes('data-fase')).toBe('procurando');
      expect(Element.prototype.scrollIntoView.mock.contexts).toEqual([
        aviso.element,
      ]);
      expect(document.activeElement).not.toBe(aviso.element);
    });

    it('para depois de 5 páginas e deixa continuar', async () => {
      comCursor();
      SeusPostsAPI.getComments.mockResolvedValue({
        data: lista([], { next_cursor: 'mais' }),
      });
      const wrapper = await montar();

      expect(SeusPostsAPI.getComments).toHaveBeenCalledTimes(5);
      await wrapper.find('[data-ia-find-more]').trigger('click');
      await flushPromises();
      expect(SeusPostsAPI.getComments).toHaveBeenCalledTimes(10);
    });

    it.each([
      [
        'a rede caiu',
        () => SeusPostsAPI.getPost.mockRejectedValueOnce(new Error('rede')),
      ],
      [
        'a Meta não mandou os comentários',
        () =>
          SeusPostsAPI.getPost.mockResolvedValueOnce({
            data: {
              perfil: { id: 'instagram-1', network: 'instagram', inbox_id: 7 },
              status: 'unavailable',
              can_manage: true,
            },
          }),
      ],
    ])(
      '%s na primeira leitura: lê de novo e cai no comentário',
      async (_caso, falhar) => {
        route.query = { ...route.query, comentario: '1' };
        responder();
        falhar();
        const wrapper = await montar();

        expect(SeusPostsAPI.getPost).toHaveBeenCalledTimes(2);
        expect(wrapper.find('[data-destaque]').exists()).toBe(true);
      }
    );

    it('sem os comentários na primeira, e a rede cai na segunda: o post continua na tela', async () => {
      responder({ comments: { status: 'unavailable' } });
      const primeira = await SeusPostsAPI.getPost();
      SeusPostsAPI.getPost
        .mockClear()
        .mockResolvedValueOnce(primeira)
        .mockRejectedValueOnce(new Error('rede'));
      const wrapper = await montar();

      expect(SeusPostsAPI.getPost).toHaveBeenCalledTimes(2);
      expect(wrapper.find('[data-seus-posts-post-erro]').exists()).toBe(false);
    });

    it('trocou de post antes de a leitura falhar: não lê o novo duas vezes, nem diz que falhou', async () => {
      let falhar;
      SeusPostsAPI.getPost.mockReturnValueOnce(
        new Promise((_resolve, reject) => {
          falhar = reject;
        })
      );
      const wrapper = await montar();
      responder();
      route.params.postId = '17900000000000002';
      await flushPromises();
      falhar(new Error('rede'));
      await flushPromises();

      expect(SeusPostsAPI.getPost).toHaveBeenCalledTimes(2);
      expect(wrapper.find('[data-seus-posts-post-erro]').exists()).toBe(false);
      route.params.postId = '17900000000000001';
    });

    it('a Meta falhou duas vezes no meio: não diz que sumiu', async () => {
      comCursor();
      SeusPostsAPI.getComments.mockRejectedValue(new Error('rede'));
      const wrapper = await montar();

      expect(SeusPostsAPI.getComments).toHaveBeenCalledTimes(2);
      expect(wrapper.find('[data-ia-find-more]').exists()).toBe(true);
      expect(wrapper.find('[data-ia-find]').attributes('data-fase')).toBe(
        'falhou'
      );
    });

    it('achado na segunda página e respondido, continua à vista, em destaque e com a caixa fechada', async () => {
      comCursor();
      SeusPostsAPI.getComments.mockResolvedValueOnce({
        data: lista([comentario('9')], { next_cursor: 'c3' }),
      });
      SeusPostsAPI.reply.mockResolvedValue({ data: {} });
      const wrapper = await montar();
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
      await linha().find('textarea').setValue('Aqui está!');
      await linha().find('form').trigger('submit');
      await flushPromises();

      expect(linhas(wrapper)).toEqual(['1', '9']);
      expect(linha().attributes('data-destaque')).toBe('true');
      expect(linha().text()).toContain('Aqui está!');
      expect(linha().find('textarea').exists()).toBe(false);
    });
  });
});
