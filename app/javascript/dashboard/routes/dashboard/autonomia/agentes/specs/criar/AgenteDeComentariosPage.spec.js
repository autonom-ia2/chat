import { flushPromises, mount } from '@vue/test-utils';
import AgenteDeComentariosPage from '../../pages/AgenteDeComentariosPage.vue';

// #3306 — criar, a partir de um post ou anúncio, o agente que só responde comentários: o que ele precisa saber, como
// responderia e, no fim, de volta ao post. Dados sintéticos.
const api = vi.hoisted(() => ({
  getPostDoCuidado: vi.fn(),
  ensaiarAgente: vi.fn(),
  criarAgente: vi.fn(),
}));
vi.mock('dashboard/components-next/contato-relacao/useProximaLigada', () => ({
  useProximaLigada: () => ({ value: false }),
}));
vi.mock('dashboard/api/comentariosIa', () => ({ default: api }));
const agentesDoPost = vi.hoisted(() => ({ anuncios: vi.fn() }));
vi.mock('dashboard/api/agentesDoPost', () => ({ default: agentesDoPost }));

const rota = vi.hoisted(() => ({ query: {} }));
const router = vi.hoisted(() => ({
  push: vi.fn(),
  replace: vi.fn(),
  back: vi.fn(),
  options: { history: { state: {} } },
  resolve: vi.fn(destino => {
    if (typeof destino !== 'string') {
      return { path: `/app/${destino.name}`, query: destino.query };
    }
    const { pathname, searchParams } = new URL(destino, 'https://painel.test');
    return { path: pathname, query: Object.fromEntries(searchParams) };
  }),
}));
vi.mock('vue-router', () => ({
  useRoute: () => rota,
  useRouter: () => router,
}));

const KEY = 'AGENTS.AGENTE_DO_POST.SO_COMENTARIOS';
const ALVO = { kind: 'post', id: '1790', perfil: 'instagram-3' };
const CUIDADO = '/app/accounts/1/seus-posts/1790/cuidar';
const ENSAIO = {
  status: 'ready',
  do_post: true,
  arquivo_lido: true,
  assunto_proibido: 'reembolso',
  exemplos: [
    {
      author: 'carla',
      text: 'Atende Campinas?',
      network: 'instagram',
      answer: 'Sim!',
    },
    {
      author: 'joao',
      text: 'Tem garantia?',
      network: 'instagram',
      answer: null,
    },
  ],
};

const montar = async (query = {}) => {
  rota.query = {
    comentarios: '1790',
    perfil: 'instagram-3',
    volta: `${CUIDADO}?perfil=instagram-3&modos=comment`,
    ...query,
  };
  const wrapper = mount(AgenteDeComentariosPage, { attachTo: document.body });
  await flushPromises();
  return wrapper;
};
const enviar = async wrapper => {
  await wrapper.get('form').trigger('submit');
  await flushPromises();
};
const anexar = async (wrapper, arquivo) => {
  const campo = wrapper.get('[data-arquivo-campo]');
  Object.defineProperty(campo.element, 'files', {
    value: [arquivo],
    configurable: true,
  });
  await campo.trigger('change');
};

describe('AgenteDeComentariosPage (#3306)', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    api.getPostDoCuidado.mockResolvedValue({
      data: { post: { text: 'Cozinha nova.', image_url: '/foto.jpg' } },
    });
    api.ensaiarAgente.mockResolvedValue({ data: ENSAIO });
    api.criarAgente.mockResolvedValue({
      data: { agente: { id: 5, name: 'Bruno' }, ligou: true },
    });
  });

  afterEach(() => {
    document.body.innerHTML = '';
  });

  it('só no comentário: mostra as respostas, cria e liga, e volta ao post já ligado', async () => {
    const wrapper = await montar();
    expect(wrapper.get('[data-post]').text()).toContain('Cozinha nova.');
    const arquivo = new File(['x'], 'tabela.pdf');
    await anexar(wrapper, arquivo);
    await wrapper.get('[data-saber]').setValue('Atendemos Campinas.');
    await enviar(wrapper);

    const enviado = {
      nome: `${KEY}.VER.NOME_PADRAO`,
      texto: 'Atendemos Campinas.',
      arquivo,
    };
    expect(api.ensaiarAgente).toHaveBeenCalledWith(ALVO, {
      ...enviado,
      assuntoProibido: undefined,
      perguntas: [`${KEY}.VER.PERGUNTAS.ONDE`, `${KEY}.VER.PERGUNTAS.PRAZO`],
    });
    const exemplos = wrapper.findAll('[data-exemplo]');
    expect(exemplos[0].text()).toContain('@carla');
    expect(exemplos[0].get('[data-resposta]').text()).toBe('Sim!');
    expect(exemplos[1].find('[data-fica]').exists()).toBe(true);

    await enviar(wrapper);
    // O assunto que o dono já tinha escrito no post vem com as respostas e não se perde.
    expect(api.criarAgente).toHaveBeenCalledWith(ALVO, {
      ...enviado,
      assuntoProibido: 'reembolso',
      ligar: true,
    });
    expect(router.replace).toHaveBeenCalledWith({
      path: CUIDADO,
      query: {
        perfil: 'instagram-3',
        modos: 'comment',
        agente: 5,
        ligou: 1,
      },
    });
    wrapper.unmount();
  });

  it('com o privado também: só cria, e o post continua de onde parou', async () => {
    api.criarAgente.mockResolvedValue({
      data: { agente: { id: 5 }, ligou: false },
    });
    const wrapper = await montar({ volta: `${CUIDADO}?modos=comment,private` });
    await enviar(wrapper);
    await enviar(wrapper);

    expect(api.criarAgente.mock.lastCall[1].ligar).toBe(false);
    expect(router.replace.mock.lastCall[0].query).toEqual({
      modos: 'comment,private',
      agente: 5,
      novo: 1,
    });
    wrapper.unmount();
  });

  // #4039: não falta resposta ao agente; o que o post promete não sai pelo comentário.
  it('quem pediu o que o post promete fica com o dono, sem o "Me contar a resposta"', async () => {
    api.ensaiarAgente.mockResolvedValue({
      data: {
        ...ENSAIO,
        exemplos: [
          { author: 'lu', text: 'TIME', answer: null, material: true },
        ],
      },
    });
    const wrapper = await montar();
    await enviar(wrapper);

    const [exemplo] = wrapper.findAll('[data-exemplo]');
    expect(exemplo.text()).toContain('VER.FICA_MATERIAL');
    expect(exemplo.find('[data-contar]').exists()).toBe(false);
    wrapper.unmount();
  });

  it('o que falta saber volta ao primeiro passo com a pergunta', async () => {
    const wrapper = await montar();
    await enviar(wrapper);
    await wrapper.get('[data-contar]').trigger('click');

    expect(wrapper.get('[data-falta]').text()).toContain(`${KEY}.SABER.FALTA`);
    wrapper.unmount();
  });

  it('arquivo que não serve é recusado antes de mandar; o que não deu para ler agora é avisado', async () => {
    const wrapper = await montar();
    await anexar(wrapper, new File(['x'], 'foto.heic'));
    expect(wrapper.get('[data-arquivo-errado]').text()).toContain(
      'MATERIAL.ERRO_ENVIO'
    );
    expect(wrapper.find('[data-arquivo]').exists()).toBe(false);

    api.ensaiarAgente.mockResolvedValue({
      data: { ...ENSAIO, arquivo_lido: false },
    });
    await anexar(wrapper, new File(['x'], 'TABELA.PDF'));
    await enviar(wrapper);
    expect(wrapper.find('[data-arquivo-depois]').exists()).toBe(true);
    wrapper.unmount();
  });

  it('falhou: diz, guarda o que a pessoa escreveu e tenta de novo', async () => {
    api.ensaiarAgente.mockResolvedValueOnce({ data: { status: 'sem_chave' } });
    const wrapper = await montar();
    await wrapper.get('[data-saber]').setValue('Atendemos Campinas.');
    await enviar(wrapper);
    expect(wrapper.get('[data-erro]').text()).toContain('sem_chave');

    await wrapper.get('[data-erro] button').trigger('click');
    await flushPromises();
    expect(api.ensaiarAgente.mock.lastCall[1].texto).toBe(
      'Atendemos Campinas.'
    );

    api.criarAgente.mockRejectedValueOnce(new Error('500'));
    await enviar(wrapper);
    expect(wrapper.get('[data-erro]').text()).toContain(`${KEY}.VER.ERRO`);
    expect(router.replace).not.toHaveBeenCalled();
    wrapper.unmount();
  });

  it('o endereço de volta só vale dentro do painel', async () => {
    const wrapper = await montar({ volta: '//outro.site/app/' });
    await wrapper.get('[data-voltar]').trigger('click');

    expect(router.push).toHaveBeenCalledWith({
      path: '/app/seus_posts_cuidar',
      query: { perfil: 'instagram-3' },
    });
    wrapper.unmount();
  });

  it('do anúncio: o alvo é o anúncio, e sem a foto dele a criação segue', async () => {
    agentesDoPost.anuncios.mockRejectedValue(new Error('403'));
    const wrapper = await montar({ comentarios: '120', perfil: undefined });
    await enviar(wrapper);

    expect(api.ensaiarAgente.mock.lastCall[0]).toEqual({
      kind: 'ad',
      id: '120',
    });
    expect(wrapper.findAll('[data-exemplo]')).toHaveLength(2);
    wrapper.unmount();
  });
});
