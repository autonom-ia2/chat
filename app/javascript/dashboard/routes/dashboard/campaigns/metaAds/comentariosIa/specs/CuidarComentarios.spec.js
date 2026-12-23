import { flushPromises, mount } from '@vue/test-utils';
import { ref } from 'vue';
import { createI18n } from 'vue-i18n';
import ptBR from 'dashboard/i18n/locale/pt_BR/metaAdsComentariosIa.json';
import ComentariosIaAPI from 'dashboard/api/comentariosIa';
import { useAlert } from 'dashboard/composables';
import instagramClient from 'dashboard/api/channel/instagramClient';
import FBChannel from 'dashboard/api/channel/fbChannel';
import CuidarComentarios from '../CuidarComentarios.vue';
import CuidarLigado from '../CuidarLigado.vue';
import { ESPERA_DO_PRIVADO } from '../useCuidado';
import { painelDoCuidado, rede } from './painelDoCuidado';

// #2212: a tela de cuidar com o Painel do servidor. Desligado, os passos do dono; ligado, o resultado e "Pausar".
// Sem can_manage, o estado aparece sem nenhum botão de escrita.
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/api/comentariosIa', () => ({
  default: {
    getCuidado: vi.fn(),
    saveCuidado: vi.fn(),
    previa: vi.fn(),
    rascunho: vi.fn(),
    lerAntigos: vi.fn(),
    mandarPrivado: vi.fn(),
    mandarDeNovo: vi.fn(),
    mandarATodos: vi.fn(),
    promessa: vi.fn(),
    getResumo: vi.fn(),
    foto: vi.fn(),
    corrigirFoto: vi.fn(),
  },
}));
const flags = ref([]);
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountScopedRoute: (name, params, query) => ({ name, params, query }),
    isCloudFeatureEnabled: flag => flags.value.includes(flag),
  }),
}));
const push = vi.fn();
const replace = vi.fn();
const rota = { path: '/cuidar', params: {}, query: {} };
vi.mock('vue-router', () => ({
  useRouter: () => ({ push, replace }),
  useRoute: () => rota,
}));
// Quem abre a tela pode (ou não) conectar a caixa (#3489: o aviso de conexão vencida).
const jornada = vi.hoisted(() => ({ conecta: true }));
// As chaves de permissão que faltam a quem abre a tela.
const chaves = vi.hoisted(() => ({ faltam: [] }));
vi.mock('dashboard/composables/useCanManage', () => ({
  usePermissionGranted: chave => ({ value: !chaves.faltam.includes(chave) }),
}));
// #3492: as caixas da store (o @ e o login da caixa) e o link do login do Instagram.
const caixas = vi.hoisted(() => ({ porId: {} }));
const config = vi.hoisted(() => ({ atual: {} }));
vi.mock('dashboard/composables/store', async importOriginal => ({
  ...(await importOriginal()),
  useMapGetter: nome => {
    if (nome === 'inboxes/getInbox') return { value: id => caixas.porId[id] };
    if (nome === 'globalConfig/get') return { value: config.atual };
    return { value: undefined };
  },
}));
vi.mock('dashboard/api/channel/instagramClient', () => ({
  default: { generateAuthorization: vi.fn() },
}));
// #4010: "Conectar o Facebook" entra de novo na mesma caixa, sem sair da tela.
const facebook = vi.hoisted(() => ({ preloadSdk: vi.fn(), login: vi.fn() }));
vi.mock('dashboard/composables/useFacebookPageConnect', () => ({
  useFacebookPageConnect: () => facebook,
}));
vi.mock('dashboard/api/channel/fbChannel', () => ({
  default: { reauthorizeFacebookPage: vi.fn() },
}));
vi.mock('dashboard/composables/useAdmin', () => ({
  useAdmin: () => ({ isAdmin: { value: true } }),
}));
vi.mock(
  'dashboard/routes/dashboard/autonomia/agentes/composables/usePermissoesDaJornada',
  () => ({
    usePermissoesDaJornada: () => ({
      podeConectarCanal: {
        __v_isRef: true,
        get value() {
          return jornada.conecta;
        },
      },
    }),
  })
);

const target = { kind: 'post', id: '1790', perfil: 'instagram-7' };
const painel = (extra = {}) =>
  painelDoCuidado({ modes: ['private'], ...extra });

const montadas = [];
const montar = async (props = {}) => {
  const wrapper = mount(CuidarComentarios, {
    props: { target, canManage: true, inboxPath: '/app/inbox/7', ...props },
    global: {
      plugins: [
        createI18n({
          legacy: false,
          locale: 'pt_BR',
          messages: { pt_BR: ptBR },
        }),
      ],
      stubs: {
        'router-link': { template: '<a><slot /></a>' },
        Dialog: {
          template: '<div><slot /><slot name="footer" /></div>',
          methods: { open() {}, close() {} },
        },
      },
    },
  });
  montadas.push(wrapper);
  await flushPromises();
  return wrapper;
};

describe('CuidarComentarios (#2212)', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    rota.query = {};
    rota.params = {};
    chaves.faltam = [];
    jornada.conecta = true;
    caixas.porId = {};
    facebook.preloadSdk.mockResolvedValue();
    facebook.login.mockResolvedValue('token-da-pessoa');
    FBChannel.reauthorizeFacebookPage.mockResolvedValue({});
  });
  afterEach(() => {
    montadas.splice(0).forEach(wrapper => wrapper.unmount());
  });

  // #4039
  it('"Mandar para as pessoas": confirma com o número lido agora, e só então manda', async () => {
    const pediu = id => ({
      id,
      kind: 'material_pending',
      network: 'instagram',
      author: `pessoa_${id}`,
      text: 'TIME',
      can_send_private: true,
      can_send_all: true,
    });
    const com = (...ids) => ({
      data: painel({
        care: 'on',
        modes: ['comment', 'private'],
        message: 'Oi!',
        to_see: ids.map(pediu),
      }),
    });
    ComentariosIaAPI.getCuidado
      .mockResolvedValueOnce(com('1', '2', '3'))
      .mockResolvedValue(com('1', '2'));
    ComentariosIaAPI.mandarATodos.mockResolvedValue({ data: { queued: 2 } });
    const wrapper = await montar();

    await wrapper.find('[data-ia-send-all]').trigger('click');
    await flushPromises();
    expect(ComentariosIaAPI.mandarATodos).not.toHaveBeenCalled();
    const confirmar = wrapper.find('[data-ia-send-all-confirm]');
    expect(confirmar.text()).toBe('Mandar só o texto para as 2');

    await confirmar.trigger('click');
    await flushPromises();
    expect(ComentariosIaAPI.mandarATodos).toHaveBeenCalledTimes(1);

    // Falta o material: abre no passo da mensagem.
    const colocar = wrapper.find('[data-ia-private-add-material]');
    expect(colocar.text()).toBe('Colocar o material');
    await colocar.trigger('click');
    await flushPromises();
    expect(wrapper.find('[data-ia-dono-message]').exists()).toBe(true);
  });

  it('com o material na mensagem, a confirmação só pergunta se manda', async () => {
    const to_see = ['1', '2'].map(id => ({
      id,
      kind: 'material_pending',
      network: 'instagram',
      author: `pessoa_${id}`,
      text: 'TIME',
      can_send_private: true,
      can_send_all: true,
    }));
    ComentariosIaAPI.getCuidado.mockResolvedValue({
      data: painel({
        care: 'on',
        modes: ['comment', 'private'],
        message: 'Pegue aqui: https://loja.com/e',
        to_see,
      }),
    });
    const wrapper = await montar();

    expect(wrapper.find('[data-ia-private-add-material]').exists()).toBe(false);
    expect(wrapper.find('[data-ia-send-all-confirm]').text()).toBe(
      'Mandar para as 2'
    );
  });

  it('desligado: os passos do dono; ligar grava com status on e a frase primeiro', async () => {
    ComentariosIaAPI.getCuidado.mockResolvedValue({
      data: painel({ message: 'Oi!', para_quem: 'Quem pedir o link' }),
    });
    ComentariosIaAPI.previa.mockResolvedValue({
      data: { recebe: { sample: true }, nao: null },
    });
    ComentariosIaAPI.saveCuidado.mockResolvedValue({
      data: painel({ care: 'on', para_quem: 'Quem pedir o link' }),
    });
    const wrapper = await montar();

    expect(wrapper.find('[data-ia-dono]').exists()).toBe(true);
    await wrapper.find('[data-ia-dono-next]').trigger('click');
    await wrapper.find('[data-ia-dono-next]').trigger('click');
    await flushPromises();
    await wrapper.find('[data-ia-dono-start]').trigger('click');
    await flushPromises();

    expect(ComentariosIaAPI.saveCuidado).toHaveBeenCalledWith(target, {
      message: 'Oi!',
      paraQuem: 'Quem pedir o link',
      phrases: ['Te mandei no privado!'],
      status: 'on',
      escrita: { temas: [], assuntoProibido: '', tom: '' },
      quem: { modes: ['private'], agent_id: null },
      entrega: { delivery: 'direct', button: null, file: null },
    });
    expect(wrapper.find('[data-ia-on]').exists()).toBe(true);
    expect(wrapper.find('[data-ia-started]').text()).toContain(
      'Quem pedir o link'
    );
  });

  it('a mensagem: o post pede o começo da mensagem à IA; o anúncio abre vazio, sem "Estou escrevendo"', async () => {
    ComentariosIaAPI.getCuidado.mockResolvedValue({ data: painel() });
    ComentariosIaAPI.rascunho.mockResolvedValue({
      data: { status: 'ready', message: 'Oi! Sai por R$ 29.' },
    });
    const post = await montar();
    await post.find('[data-ia-dono-next]').trigger('click');
    expect(post.find('[data-ia-dono-message]').element.value).toBe(
      'Oi! Sai por R$ 29.'
    );

    ComentariosIaAPI.rascunho.mockClear();
    const anuncio = await montar({ target: { kind: 'ad', id: '120' } });
    await anuncio.find('[data-ia-dono-next]').trigger('click');
    expect(anuncio.find('[data-ia-dono-writing]').exists()).toBe(false);
    expect(anuncio.find('[data-ia-dono-message]').element.value).toBe('');
    expect(ComentariosIaAPI.rascunho).not.toHaveBeenCalled();
  });

  it('a mensagem (#2454): com a flag meta_ads_comentarios_ia, pede "o que eu vi na foto"; sem ela, nada', async () => {
    ComentariosIaAPI.getCuidado.mockResolvedValue({ data: painel() });
    ComentariosIaAPI.rascunho.mockResolvedValue({
      data: { status: 'no_offer' },
    });
    ComentariosIaAPI.foto.mockResolvedValue({
      data: { status: 'ready', text: 'Um bolo de cenoura', corrected: false },
    });

    const sem = await montar();
    await sem.find('[data-ia-dono-next]').trigger('click');
    expect(sem.find('[data-ia-foto]').exists()).toBe(false);
    expect(ComentariosIaAPI.foto).not.toHaveBeenCalled();

    flags.value = ['meta_ads_comentarios_ia'];
    const com = await montar();
    await com.find('[data-ia-dono-next]').trigger('click');
    await flushPromises();
    flags.value = [];

    expect(com.find('[data-ia-foto]').text()).toContain('Um bolo de cenoura');
    expect(ComentariosIaAPI.foto).toHaveBeenCalledWith(target);
  });

  it('ligar que falha avisa e fica nos passos', async () => {
    ComentariosIaAPI.getCuidado.mockResolvedValue({
      data: painel({ message: 'Oi!', para_quem: 'Quem pedir o link' }),
    });
    ComentariosIaAPI.previa.mockResolvedValue({ data: null });
    ComentariosIaAPI.saveCuidado.mockRejectedValue(new Error('x'));
    const wrapper = await montar();
    await wrapper.find('[data-ia-dono-next]').trigger('click');
    await wrapper.find('[data-ia-dono-next]').trigger('click');
    await flushPromises();
    await wrapper.find('[data-ia-dono-start]').trigger('click');
    await flushPromises();

    expect(useAlert).toHaveBeenCalledWith(
      'Não consegui guardar agora. Tente de novo.'
    );
    expect(wrapper.find('[data-ia-dono]').exists()).toBe(true);
  });

  it.each([
    [403, null, 'Você não tem acesso ao cuidado dos comentários deste post.'],
    [
      422,
      'invalid_message',
      'A mensagem ficou longa demais para a Meta. Tire um pouco do texto.',
    ],
    [422, 'invalid_para_quem', 'Ficou longo demais. Use até 500 letras.'],
    [
      422,
      'invalid_agent',
      'Este agente não pode responder agora. Volte ao primeiro passo e escolha outro.',
    ],
    [422, 'invalid_file', 'Não consegui enviar o arquivo. Tente de novo.'],
    [500, null, 'Não consegui guardar agora. Tente de novo.'],
  ])(
    'ligar que falha com %s %s diz o porquê',
    async (status, codigo, aviso) => {
      ComentariosIaAPI.getCuidado.mockResolvedValue({
        data: painel({ message: 'Oi!', para_quem: 'Quem pedir o link' }),
      });
      ComentariosIaAPI.previa.mockResolvedValue({ data: null });
      ComentariosIaAPI.saveCuidado.mockRejectedValue(
        Object.assign(new Error('x'), {
          response: { status, data: codigo ? { error: codigo } : {} },
        })
      );
      const wrapper = await montar();
      await wrapper.find('[data-ia-dono-next]').trigger('click');
      await wrapper.find('[data-ia-dono-next]').trigger('click');
      await flushPromises();
      await wrapper.find('[data-ia-dono-start]').trigger('click');
      await flushPromises();

      expect(useAlert).toHaveBeenCalledWith(aviso);
    }
  );

  it('ligado: um comentário sem conversa leva de volta ao post, e o botão diz isso', async () => {
    ComentariosIaAPI.getCuidado.mockResolvedValue({
      data: painel({
        care: 'on',
        to_see: [
          {
            id: 'c-1',
            network: 'instagram',
            author: 'ana',
            text: 'Péssimo',
            kind: 'complaint',
          },
        ],
      }),
    });
    const wrapper = await montar();
    const botao = wrapper.find('[data-ia-reply-comment]');

    expect(botao.text()).toBe('Ver no post');
    await botao.trigger('click');
    expect(wrapper.emitted('reply')).toHaveLength(1);
    expect(wrapper.emitted('back')).toBeUndefined();
  });

  // #3489: o botão "Chamar no privado" nos comentários que ficaram com o dono, no post e no anúncio.
  describe('chamar no privado (#3489)', () => {
    const esperando = (extra = {}) => ({
      id: 'c-1',
      network: 'instagram',
      author: 'rany',
      text: 'Music',
      kind: 'unread',
      can_send_private: true,
      owner_tried_at: null,
      ...extra,
    });
    const ligado = (to_see, extra = {}) =>
      ComentariosIaAPI.getCuidado.mockResolvedValue({
        data: painel({
          care: 'on',
          to_see,
          message: 'Oi! O catálogo está aqui.',
          button: { title: 'Ver catálogo', url: 'https://loja.com/catalogo' },
          ...extra,
        }),
      });
    const aceito = () =>
      ComentariosIaAPI.mandarPrivado.mockResolvedValue({
        data: { queued: true },
      });
    const recusa = (status, codigo) =>
      ComentariosIaAPI.mandarPrivado.mockRejectedValue(
        Object.assign(new Error('x'), {
          response: { status, data: { error: codigo } },
        })
      );
    const chamar = async wrapper => {
      await wrapper.find('[data-ia-send-private]').trigger('click');
      await wrapper.find('[data-ia-private-confirm]').trigger('click');
      await flushPromises();
    };

    it('o botão abre a confirmação com a prévia; só "Mandar" pede o envio, e o cartão avisa para quem está indo', async () => {
      ligado([esperando()]);
      aceito();
      const wrapper = await montar();

      await wrapper.find('[data-ia-send-private]').trigger('click');
      expect(ComentariosIaAPI.mandarPrivado).not.toHaveBeenCalled();
      const previa = wrapper.find('[data-ia-private-preview]');
      expect(previa.find('[data-ia-private-title]').text()).toBe(
        'Chamar @rany no privado?'
      );
      expect(previa.text()).toContain('@rany comentou: “Music”');
      expect(previa.text()).toContain('No privado, chega assim:');
      expect(previa.find('[data-ia-private-frame]').text()).toContain(
        'Instagram · mensagem'
      );
      expect(previa.find('[data-ia-private-frame]').text()).toContain(
        'Oi! O catálogo está aqui.'
      );
      expect(previa.find('[data-ia-private-frame]').text()).toContain(
        'Ver catálogo'
      );
      expect(previa.find('[data-ia-private-phrase]').text()).toBe(
        'No comentário, aparece uma resposta como esta: “Te mandei no privado!”.'
      );
      const troca = previa.find('[data-ia-private-may-change]');
      expect(troca.text()).toBe(
        'O agente pode trocar algumas palavras da mensagem para combinar com o que a pessoa escreveu.'
      );
      expect(troca.classes()).toContain('text-sm');
      // O aviso fica logo abaixo da moldura da mensagem, antes da frase do comentário.
      const html = previa.html();
      expect(html.indexOf('data-ia-private-frame')).toBeLessThan(
        html.indexOf('data-ia-private-may-change')
      );
      expect(html.indexOf('data-ia-private-may-change')).toBeLessThan(
        html.indexOf('data-ia-private-phrase')
      );
      // Sem a barrinha de arrastar do celular.
      expect(previa.find('.h-1.w-10').exists()).toBe(false);
      expect(previa.text()).toContain('Depois de mandar, não dá para apagar.');
      expect(wrapper.find('[data-ia-private-confirm]').text()).toBe('Mandar');
      expect(wrapper.find('[data-ia-private-back]').text()).toBe('Voltar');

      await wrapper.find('[data-ia-private-confirm]').trigger('click');
      await flushPromises();

      expect(ComentariosIaAPI.mandarPrivado).toHaveBeenCalledWith(
        target,
        'c-1'
      );
      const status = wrapper.find('[data-ia-private-status="na_fila"]');
      expect(status.text()).toBe(
        'Mandando para @rany. Em 1 minuto chega, e este comentário sai daqui.'
      );
      // Na fila o motivo some: não diz "não mandei nada" ao lado de "Mandando".
      expect(wrapper.find('[data-ia-reason]').exists()).toBe(false);
      expect(wrapper.find('[data-ia-send-private]').exists()).toBe(false);
    });

    it('com um arquivo do dono, o título nomeia o arquivo; a prévia dá o nome da caixa', async () => {
      ligado([esperando()], {
        file: {
          name: 'catalogo.pdf',
          type: 'application/pdf',
          size: 10,
          url: 'https://x/c.pdf',
        },
        responders: [rede({ caixa: 'Loja no Instagram' })],
      });
      const wrapper = await montar();

      await wrapper.find('[data-ia-send-private]').trigger('click');

      expect(wrapper.find('[data-ia-private-title]').text()).toBe(
        'Chamar @rany no privado com “catalogo.pdf”?'
      );
      expect(wrapper.find('[data-ia-private-frame]').text()).toContain(
        'Loja no Instagram'
      );
    });

    it('o botão se chama "Chamar no privado", com o nome da pessoa para o leitor de tela', async () => {
      ligado([esperando()]);
      const wrapper = await montar();
      const botao = wrapper.find('[data-ia-send-private]');

      expect(botao.text()).toBe('Chamar no privado');
      expect(botao.attributes('aria-label')).toBe('Chamar @rany no privado');
      expect(wrapper.find('[data-ia-private-hint]').exists()).toBe(false);
    });

    it('sem a escrita por IA, a prévia não promete que o agente troca palavras', async () => {
      ligado([esperando()], { writes: false });
      const wrapper = await montar();
      await wrapper.find('[data-ia-send-private]').trigger('click');

      expect(wrapper.find('[data-ia-private-preview]').text()).not.toContain(
        'trocar algumas palavras'
      );
    });

    it('serve para anúncio também (alvo ad)', async () => {
      const anuncio = { kind: 'ad', id: '120' };
      ligado([esperando()]);
      aceito();
      const wrapper = await montar({ target: anuncio, origin: 'anuncio' });

      await chamar(wrapper);

      expect(ComentariosIaAPI.mandarPrivado).toHaveBeenCalledWith(
        anuncio,
        'c-1'
      );
    });

    it('com o botão, o motivo é curto (o botão diz o caminho); sem ele, o motivo aponta o comentário', async () => {
      ligado([esperando(), esperando({ id: 'c-2', can_send_private: false })]);
      const wrapper = await montar();
      const linhas = wrapper.findAll('[data-ia-to-see-row]');

      expect(linhas[0].find('[data-ia-reason]').text()).toBe(
        'Comentou e eu não cheguei a ler, então não mandei nada.'
      );
      expect(linhas[1].find('[data-ia-reason]').text()).toContain(
        'Responda você, se quiser.'
      );
    });

    it('o cartão: quem e quando, o comentário num balão entre aspas, o motivo e as ações embaixo, sem coluna lateral', async () => {
      ligado([esperando({ created_time: new Date().toISOString() })]);
      const wrapper = await montar();
      const linha = wrapper.find('[data-ia-to-see-row]');

      expect(linha.classes()).toContain('flex-col');
      expect(linha.classes()).not.toContain('sm:flex-row');
      expect(linha.find('[data-ia-comment]').text()).toBe('“Music”');
      expect(linha.find('[data-ia-comment]').classes()).toEqual(
        expect.arrayContaining(['rounded-2xl', 'bg-n-alpha-2', 'w-fit'])
      );
      const acoes = linha.find('[data-ia-send-private]').element.parentElement;
      expect(acoes.className).toContain('flex-row');
      expect(acoes.className).toContain('flex-wrap');
      expect(acoes.className).not.toContain('sm:w-');
      expect(linha.find('[data-ia-send-private]').classes()).toEqual(
        expect.arrayContaining(['whitespace-nowrap', 'w-full', 'sm:w-auto'])
      );
      // No celular o cartão não é um quadro dentro de outro quadro: sem moldura própria, com linha entre os cartões.
      expect(linha.classes()).toEqual(
        expect.arrayContaining([
          'max-sm:ring-0',
          'max-sm:px-0',
          'max-sm:border-b',
        ])
      );
      // Ordem: autor, balão, motivo, ações.
      const html = linha.html();
      expect(html.indexOf('data-ia-comment')).toBeLessThan(
        html.indexOf('data-ia-reason')
      );
      expect(html.indexOf('data-ia-reason')).toBeLessThan(
        html.indexOf('data-ia-send-private')
      );
    });

    it('"Ver no post" é sempre um link ao lado do botão principal, com ícone de link externo', async () => {
      ligado([esperando(), esperando({ id: 'c-2', can_send_private: false })]);
      const wrapper = await montar();

      const links = wrapper.findAll('[data-ia-reply-comment]');
      expect(links).toHaveLength(2);
      links.forEach(link => {
        expect(link.html()).toContain('i-lucide-external-link');
        expect(link.classes().join(' ')).toContain('text-n-slate-11');
      });
    });

    it('com comentários esperando, "Ver na caixa" fica secundário: o azul é só do botão do cartão', async () => {
      ligado([esperando()]);
      const com = await montar();
      expect(com.find('[data-ia-inbox]').classes().join(' ')).not.toContain(
        'bg-n-blue-11'
      );

      ligado([]);
      const sem = await montar();
      expect(sem.find('[data-ia-inbox]').classes().join(' ')).toContain(
        'bg-n-blue-11'
      );
    });

    it('sem a liberação do servidor (reclamação, já mandado, passou de 7 dias): nenhum botão e nenhuma linha de "não dá"', async () => {
      ligado([
        esperando({ can_send_private: false, kind: 'complaint' }),
        esperando({ id: 'c-2', can_send_private: false, kind: 'older' }),
      ]);
      const wrapper = await montar();

      expect(wrapper.find('[data-ia-send-private]').exists()).toBe(false);
      expect(wrapper.find('[data-ia-private-none]').exists()).toBe(false);
    });

    it('rede sem privado: uma linha curta diz o caminho, no lugar do botão', async () => {
      ligado([esperando({ can_send_private: false })], {
        private_available: false,
      });
      const wrapper = await montar();

      expect(wrapper.find('[data-ia-send-private]').exists()).toBe(false);
      expect(wrapper.find('[data-ia-private-none]').text()).toBe(
        'Aqui não dá para chamar no privado: responda no comentário.'
      );
    });

    it('quem só vê o cuidado não vê o botão nem a linha', async () => {
      ligado([esperando()]);
      const wrapper = await montar({ canManage: false });

      expect(wrapper.find('[data-ia-send-private]').exists()).toBe(false);
      expect(wrapper.find('[data-ia-private-none]').exists()).toBe(false);
    });

    it('com um botão principal, "Abrir na caixa" vira link de texto, e o botão fica na altura de toque', async () => {
      ligado([esperando({ conversation_path: '/app/inbox/7/c/9' })]);
      const wrapper = await montar();
      const caixa = wrapper.find('[data-ia-open-inbox]');

      expect(caixa.text()).toBe('Abrir na caixa');
      expect(caixa.classes().join(' ')).toContain('text-n-slate-11');
      expect(wrapper.find('[data-ia-send-private]').classes()).toContain(
        '!min-h-11'
      );
    });

    it('o comentário sai da lista: aviso fixo no topo do grupo, com o nome', async () => {
      vi.useFakeTimers();
      try {
        ligado([esperando()]);
        aceito();
        const wrapper = await montar();
        await chamar(wrapper);

        ligado([]);
        await vi.advanceTimersByTimeAsync(ESPERA_DO_PRIVADO.cada);
        await flushPromises();

        expect(wrapper.find('[data-ia-private-notice="saiu"]').text()).toBe(
          'Pronto. @rany recebeu a mensagem no privado.'
        );
        expect(
          wrapper.find('[data-ia-private-notices]').attributes('role')
        ).toBe('status');
        expect(useAlert).toHaveBeenCalledWith(
          'Pronto. @rany recebeu no privado.'
        );
      } finally {
        vi.useRealTimers();
      }
    });

    it('o pedido rodou e a Meta recusou: o motivo real, e o botão volta como "Tentar de novo" (o servidor decide)', async () => {
      vi.useFakeTimers();
      try {
        ligado([esperando()]);
        aceito();
        const wrapper = await montar();
        await chamar(wrapper);

        ligado([
          esperando({
            kind: 'failed',
            owner_tried_at: '2026-12-08T10:00:00Z',
          }),
        ]);
        await vi.advanceTimersByTimeAsync(ESPERA_DO_PRIVADO.cada);
        await flushPromises();

        expect(wrapper.find('[data-ia-private-status="error"]').text()).toBe(
          'A Meta não deixou mandar agora. Toque em “Tentar de novo” ou responda no comentário.'
        );
        expect(wrapper.find('[data-ia-send-private]').text()).toBe(
          'Tentar de novo'
        );
      } finally {
        vi.useRealTimers();
      }
    });

    it('o pedido ainda não rodou depois do prazo: "demorou", e o botão volta como "Tentar de novo"', async () => {
      vi.useFakeTimers();
      try {
        ligado([esperando()]);
        aceito();
        const wrapper = await montar();
        await chamar(wrapper);

        await vi.advanceTimersByTimeAsync(ESPERA_DO_PRIVADO.ate + 10000);
        await flushPromises();

        expect(wrapper.find('[data-ia-private-status="error"]').text()).toBe(
          'Ainda não consegui mandar. Toque em “Tentar de novo” daqui a pouco.'
        );
        expect(wrapper.find('[data-ia-send-private]').text()).toBe(
          'Tentar de novo'
        );
      } finally {
        vi.useRealTimers();
      }
    });

    it('a Meta fora do ar passa sozinha: o botão volta como "Tentar de novo"', async () => {
      ligado([esperando()]);
      recusa(422, 'meta_unavailable');
      const wrapper = await montar();

      await chamar(wrapper);

      expect(wrapper.find('[data-ia-private-status="error"]').text()).toMatch(
        /A Meta não respondeu/
      );
      expect(wrapper.find('[data-ia-send-private]').text()).toBe(
        'Tentar de novo'
      );
    });

    it('a conexão venceu: um aviso só no topo do grupo, com o nome da rede, e nenhum cartão oferece o botão', async () => {
      ligado([esperando(), esperando({ id: 'c-2', author: 'ana' })]);
      recusa(422, 'needs_login');
      const wrapper = await montar();

      await wrapper.findAll('[data-ia-send-private]')[0].trigger('click');
      await wrapper.find('[data-ia-private-confirm]').trigger('click');
      await flushPromises();

      const aviso = wrapper.find('[data-ia-private-connection]');
      expect(aviso.text()).toContain(
        'A mensagem para @rany não foi: o Instagram desconectou. Toque em “Conectar o Instagram”.'
      );
      expect(aviso.text()).toContain(
        'Depois, volte aqui e toque em “Chamar no privado”.'
      );
      // Enquanto a conexão está vencida, o motivo do cartão não manda tocar num botão que não está lá.
      const motivos = wrapper
        .findAll('[data-ia-reason]')
        .map(motivo => motivo.text());
      expect(motivos[0]).toBe(
        'Comentou e eu não cheguei a ler, então não mandei nada.'
      );
      expect(motivos.join(' ')).not.toContain('toque em “Chamar no privado”');
      expect(aviso.classes()).toContain('bg-n-amber-2');
      expect(aviso.text()).not.toContain('Meta');
      expect(wrapper.findAll('[data-ia-private-connection]')).toHaveLength(1);
      expect(wrapper.find('[data-ia-send-private]').exists()).toBe(false);
      expect(wrapper.find('[data-ia-private-status="error"]').exists()).toBe(
        false
      );
      const conectar = wrapper.find('[data-ia-private-connect]');
      expect(conectar.text()).toBe('Conectar o Instagram');
      await conectar.trigger('click');
      expect(push).toHaveBeenCalledWith({
        name: 'settings_inbox_new',
        params: undefined,
        query: undefined,
      });
    });

    describe('conectar de novo sem sair da tela (#3492)', () => {
      const assign = vi.fn();
      const LOGIN = { data: { url: 'https://instagram.example/login' } };
      const AVISO = ptBR.META_ADS_COMMENTS_AI.SCREEN.AVISO_IG;
      const MARCA = 'cuidado-ig-entrou-7';
      const abrir = vi.spyOn(window, 'open').mockImplementation(() => null);
      beforeEach(() => {
        vi.stubGlobal('location', { assign, href: 'https://painel/cuidar' });
        abrir.mockClear();
        window.localStorage.removeItem(MARCA);
        caixas.porId = { 7: { id: 7, provider_name: 'corretora' } };
        config.atual = {
          whatsappConnectionHelpEmail: 'atendimento@hub2you.ai',
        };
      });
      afterEach(() => {
        vi.unstubAllGlobals();
        config.atual = {};
      });
      const doAnuncio = {
        target: { kind: 'ad', id: '120254710382770416' },
        origin: 'anuncio',
      };
      const semLista = (status, extra = {}) =>
        ComentariosIaAPI.getCuidado.mockResolvedValue({
          data: painel({ care: 'on', para_quem: 'x', status, ...extra }),
        });
      const aviso = wrapper => wrapper.find('[data-ia-aviso-ig]');

      it('o privado recusado no post: o cartão aponta para o aviso do alto, que reconecta a mesma caixa', async () => {
        instagramClient.generateAuthorization.mockResolvedValue(LOGIN);
        ligado([esperando()]);
        recusa(422, 'needs_login');
        const wrapper = await montar({ instagramInboxId: 7 });

        await chamar(wrapper);
        const cartao = wrapper.find('[data-ia-private-connection]');
        expect(cartao.text()).toContain(
          'A mensagem para @rany não foi enviada. O que fazer está no aviso no alto da tela.'
        );
        expect(cartao.find('[data-ia-private-connect]').exists()).toBe(false);
        // O motivo da IA ("não mandei nada") não desmente o cartão.
        expect(wrapper.find('[data-ia-reason]').exists()).toBe(false);
        expect(cartao.find('[data-ia-private-ver-aviso]').text()).toBe(
          'Ver o aviso'
        );
        expect(aviso(wrapper).attributes('data-ia-aviso-ig')).toBe(
          'desconectou'
        );
        expect(aviso(wrapper).text()).toContain(AVISO.DESCONECTOU.TITULO);
        expect(wrapper.find('[data-ia-aviso-ig-texto]').text()).toBe(
          'Por isso, não consigo mandar mensagens no privado. Entre de novo com o @corretora: leva um minuto, e esta tela abre sozinha depois.'
        );

        const entrar = wrapper.find('[data-ia-aviso-ig-entrar]');
        expect(entrar.text()).toBe('Entrar no Instagram');
        await entrar.trigger('click');
        await flushPromises();
        expect(instagramClient.generateAuthorization).toHaveBeenCalledWith({
          inbox_id: 7,
          return_to: 'meta_ads',
          purpose: 'cuidado_post',
          post_id: '1790',
        });
        expect(assign).toHaveBeenCalledWith('https://instagram.example/login');
        expect(push).not.toHaveBeenCalled();
      });

      it('no anúncio: a caixa do Instagram vem do Painel e a volta é ao anúncio', async () => {
        instagramClient.generateAuthorization.mockResolvedValue(LOGIN);
        ligado([esperando()], { inbox_id: 7 });
        recusa(422, 'needs_login');
        const wrapper = await montar(doAnuncio);

        await chamar(wrapper);
        await wrapper.find('[data-ia-aviso-ig-entrar]').trigger('click');
        await flushPromises();

        expect(instagramClient.generateAuthorization).toHaveBeenCalledWith({
          inbox_id: 7,
          return_to: 'meta_ads',
          purpose: 'cuidado_anuncio',
          ad_id: '120254710382770416',
        });
      });

      it('Painel sem a lista: o aviso do Instagram, e o selo e "Ver na caixa" não fingem que está andando', async () => {
        semLista('needs_login', { inbox_id: 7 });
        const wrapper = await montar(doAnuncio);

        expect(aviso(wrapper).attributes('data-ia-aviso-ig')).toBe(
          'desconectou'
        );
        expect(wrapper.find('[data-ia-aviso-ig-texto]').text()).toBe(
          'Enquanto isso, não consigo ler os comentários. Entre de novo com o @corretora: leva um minuto, e esta tela abre sozinha depois.'
        );
        expect(aviso(wrapper).text()).toContain(AVISO.DESCONECTOU.DICA);
        expect(wrapper.find('[data-ia-painel-problem]').exists()).toBe(false);
        expect(wrapper.find('[data-ia-badge]').text()).toBe(
          'Parado até o Instagram voltar'
        );
        expect(wrapper.find('[data-ia-pause]').exists()).toBe(false);
        expect(wrapper.find('[data-ia-inbox]').classes().join(' ')).not.toMatch(
          /blue/
        );
      });

      it('a leitura do post falhou pelo login (422, sem Painel): o mesmo aviso, sem beco', async () => {
        ComentariosIaAPI.getCuidado.mockRejectedValue(
          Object.assign(new Error('x'), {
            response: { status: 422, data: { error: 'needs_permission' } },
          })
        );
        const wrapper = await montar({ instagramInboxId: 7 });

        expect(wrapper.find('[data-ia-error]').exists()).toBe(false);
        expect(wrapper.find('[data-ia-aviso-ig-entrar]').exists()).toBe(true);
      });

      it('sem poder trocar a credencial da caixa: manda o link desta tela a quem cuida da conta', async () => {
        chaves.faltam = ['integration_manage'];
        semLista('needs_login');
        const wrapper = await montar({ instagramInboxId: 7 });

        expect(aviso(wrapper).attributes('data-ia-aviso-ig')).toBe('pedir');
        expect(wrapper.find('[data-ia-aviso-ig-texto]').text()).toBe(
          AVISO.PEDIR.TEXTO
        );
        expect(wrapper.find('[data-ia-aviso-ig-entrar]').exists()).toBe(false);
        expect(wrapper.find('[data-ia-aviso-ig-copiar-link]').text()).toBe(
          'Copiar o link desta tela'
        );
        expect(push).not.toHaveBeenCalled();
      });

      describe('no Facebook (#4010)', () => {
        const daPagina = { facebookInboxId: 9 };
        const problema = wrapper => wrapper.find('[data-ia-painel-problem]');
        const conectarOFacebook = async wrapper => {
          await wrapper.find('[data-ia-painel-connect]').trigger('click');
          await flushPromises();
        };

        it('no post da Página: entra de novo na mesma caixa, sem sair da tela, e a lista volta', async () => {
          semLista('needs_login', { network: 'facebook' });
          const wrapper = await montar(daPagina);

          expect(problema(wrapper).text()).toContain(
            'O Facebook desconectou. Conecte de novo'
          );
          expect(wrapper.text()).toContain('Parado até o Facebook voltar');
          expect(aviso(wrapper).exists()).toBe(false);
          // A janela do Facebook só abre no próprio toque com o SDK já carregado.
          expect(facebook.preloadSdk).toHaveBeenCalled();

          ligado([esperando({ network: 'facebook' })], { network: 'facebook' });
          await conectarOFacebook(wrapper);

          expect(FBChannel.reauthorizeFacebookPage).toHaveBeenCalledWith({
            omniauthToken: 'token-da-pessoa',
            inboxId: 9,
          });
          expect(push).not.toHaveBeenCalled();
          expect(problema(wrapper).exists()).toBe(false);
          expect(wrapper.find('[data-ia-to-see-row]').exists()).toBe(true);
          expect(wrapper.find('[data-ia-facebook-back]').text()).toBe(
            'Pronto, o Facebook voltou. Já estou lendo os comentários de novo.'
          );
        });

        it('a leitura do post falhou pelo login (422, sem Painel nem post): o mesmo aviso, com o botão, e a lista volta', async () => {
          ComentariosIaAPI.getCuidado.mockRejectedValue(
            Object.assign(new Error('x'), {
              response: { status: 422, data: { error: 'needs_permission' } },
            })
          );
          const wrapper = await montar(daPagina);

          expect(wrapper.find('[data-ia-error]').exists()).toBe(false);
          expect(aviso(wrapper).exists()).toBe(false);
          expect(problema(wrapper).text()).toContain(
            'O Facebook desconectou. Conecte de novo'
          );

          ligado([esperando({ network: 'facebook' })], { network: 'facebook' });
          await conectarOFacebook(wrapper);

          expect(problema(wrapper).exists()).toBe(false);
          expect(wrapper.find('[data-ia-facebook-back]').exists()).toBe(true);
        });

        it('entrou com outro Facebook, ou deixou a Página desmarcada: diz isso, sem o recado de erro, e pede de novo', async () => {
          semLista('needs_login', { network: 'facebook' });
          FBChannel.reauthorizeFacebookPage.mockRejectedValue({
            response: { status: 422 },
          });
          const wrapper = await montar(daPagina);

          await conectarOFacebook(wrapper);
          expect(problema(wrapper).text()).toContain(
            'não achei esta Página nesse Facebook'
          );
          expect(useAlert).not.toHaveBeenCalled();
          await conectarOFacebook(wrapper);

          expect(facebook.login.mock.calls[1][1]).toEqual({ askAgain: true });
        });

        it('entrou com outro Facebook e só o privado travou: o recado diz', async () => {
          ligado([esperando({ network: 'facebook' })], { network: 'facebook' });
          recusa(422, 'needs_login');
          FBChannel.reauthorizeFacebookPage.mockRejectedValue({
            response: { status: 422 },
          });
          const wrapper = await montar(daPagina);
          await chamar(wrapper);

          await wrapper.find('[data-ia-private-connect]').trigger('click');
          await flushPromises();

          expect(useAlert).toHaveBeenCalledWith(
            expect.stringContaining('não achei esta Página nesse Facebook')
          );
        });

        it('entrou e ainda falta permissão: diz, e o próximo toque pede de novo o que foi recusado', async () => {
          semLista('needs_permission', { network: 'facebook' });
          const wrapper = await montar(daPagina);

          await conectarOFacebook(wrapper);
          expect(problema(wrapper).text()).toContain(
            'Toque de novo e aceite tudo. Se continuar assim, fale com o suporte.'
          );
          await conectarOFacebook(wrapper);

          expect(facebook.login.mock.calls.map(([, opcoes]) => opcoes)).toEqual(
            [undefined, { askAgain: true }]
          );
        });

        it('fechou a janela do Facebook: nada muda, e o botão continua lá', async () => {
          facebook.login.mockResolvedValue(null);
          semLista('needs_login', { network: 'facebook' });
          const wrapper = await montar(daPagina);

          await conectarOFacebook(wrapper);

          expect(FBChannel.reauthorizeFacebookPage).not.toHaveBeenCalled();
          expect(problema(wrapper).text()).toContain('O Facebook desconectou.');
          expect(wrapper.find('[data-ia-painel-connect]').exists()).toBe(true);
        });

        it('sem poder trocar a credencial da caixa: diz a quem pedir, sem o botão', async () => {
          chaves.faltam = ['integration_manage'];
          semLista('needs_login', { network: 'facebook' });
          const wrapper = await montar(daPagina);

          expect(wrapper.find('[data-ia-painel-connect]').exists()).toBe(false);
          expect(problema(wrapper).text()).toContain(
            ptBR.META_ADS_COMMENTS_AI.QUEM.ASK
          );
        });

        it('no anúncio, quem lê é a conexão dos Anúncios da Meta: o botão leva a ela', async () => {
          semLista('needs_login', { network: 'facebook' });
          const wrapper = await montar(doAnuncio);

          const conectar = wrapper.find('[data-ia-painel-connect]');
          expect(conectar.text()).toBe('Conectar os Anúncios da Meta');
          expect(problema(wrapper).text()).toContain(
            'A conexão com os Anúncios da Meta caiu.'
          );
          expect(wrapper.text()).toContain('Parado até a Meta voltar');
          await conectar.trigger('click');
          expect(push).toHaveBeenCalledWith(
            expect.objectContaining({ name: 'campaigns_meta_ads_index' })
          );
        });

        it('o privado recusado pelo login: depois de conectar, "Chamar no privado" volta', async () => {
          ligado([esperando({ network: 'facebook' })], { network: 'facebook' });
          recusa(422, 'needs_login');
          const wrapper = await montar(daPagina);
          await chamar(wrapper);
          expect(wrapper.find('[data-ia-send-private]').exists()).toBe(false);

          await wrapper.find('[data-ia-private-connect]').trigger('click');
          await flushPromises();

          expect(FBChannel.reauthorizeFacebookPage).toHaveBeenCalled();
          expect(wrapper.find('[data-ia-private-connection]').exists()).toBe(
            false
          );
          expect(wrapper.find('[data-ia-send-private]').exists()).toBe(true);
        });
      });

      it('volta do login que deu certo: "Pronto", e o aviso sai do endereço', async () => {
        rota.query = { perfil: 'instagram-7', conexao: 'ok' };
        ligado([esperando()]);
        const wrapper = await montar({ instagramInboxId: 7 });

        expect(aviso(wrapper).attributes('data-ia-aviso-ig')).toBe('voltou');
        expect(aviso(wrapper).text()).toBe(AVISO.VOLTOU);
        expect(replace).toHaveBeenCalledWith({
          query: { perfil: 'instagram-7' },
        });
        // Voltou a ler: a próxima queda começa de novo pelo "Entrar no Instagram".
        expect(window.localStorage.getItem(MARCA)).toBeNull();
      });

      it('entrou e o Instagram ainda não deixa ler: falta liberar, com o pedido pronto por e-mail', async () => {
        instagramClient.generateAuthorization.mockResolvedValue(LOGIN);
        rota.query = { conexao: 'ok' };
        semLista('needs_permission');
        const wrapper = await montar({ instagramInboxId: 7 });

        expect(aviso(wrapper).attributes('data-ia-aviso-ig')).toBe('em_teste');
        expect(aviso(wrapper).text()).toContain(
          'Falta um passo: liberar o @corretora'
        );
        expect(window.localStorage.getItem(MARCA)).not.toBeNull();

        const pedido = wrapper.find('[data-ia-pedido-botao]');
        expect(pedido.text()).toBe('Pedir a liberação por e-mail');
        await pedido.trigger('click');
        await flushPromises();
        const [url, alvo] = abrir.mock.calls[0];
        expect(url.startsWith('mailto:atendimento@hub2you.ai?subject=')).toBe(
          true
        );
        expect(decodeURIComponent(url)).toContain('Instagram: @corretora');
        expect(alvo).toBe('_blank');
        expect(
          wrapper.find('[data-ia-pedido-endereco]').attributes('data-tocou')
        ).toBeDefined();

        // Liberado: entrar de novo reconecta a mesma caixa.
        await wrapper.find('[data-ia-aviso-ig-entrar]').trigger('click');
        await flushPromises();
        expect(instagramClient.generateAuthorization).toHaveBeenCalledWith(
          expect.objectContaining({ inbox_id: 7 })
        );
      });

      it('já entrou nos últimos 7 dias: abre direto no pedido da liberação; passou disso, começa do login', async () => {
        window.localStorage.setItem(MARCA, String(Date.now() - 1000));
        semLista('needs_permission');
        const wrapper = await montar({ instagramInboxId: 7 });
        expect(aviso(wrapper).attributes('data-ia-aviso-ig')).toBe('em_teste');

        window.localStorage.setItem(
          MARCA,
          String(Date.now() - 8 * 24 * 60 * 60 * 1000)
        );
        const depois = await montar({ instagramInboxId: 7 });
        expect(aviso(depois).attributes('data-ia-aviso-ig')).toBe(
          'desconectou'
        );
      });

      it('volta do login que não deu: um aviso, um botão, e a liberação recolhida embaixo', async () => {
        instagramClient.generateAuthorization.mockResolvedValue(LOGIN);
        rota.query = { conexao: 'nao_deu' };
        semLista('needs_login');
        const wrapper = await montar({ instagramInboxId: 7 });

        expect(aviso(wrapper).attributes('data-ia-aviso-ig')).toBe('nao_deu');
        expect(wrapper.find('[data-ia-aviso-ig-texto]').text()).toBe(
          'Seus comentários e respostas continuam aqui. Entre de novo com o @corretora. Se o Instagram abrir com outro perfil, troque para o @corretora antes de continuar.'
        );
        expect(wrapper.find('[data-ia-painel-problem]').exists()).toBe(false);
        expect(wrapper.findAll('[data-ia-aviso-ig-entrar]')).toHaveLength(1);
        expect(wrapper.find('[data-ia-aviso-ig-entrar]').text()).toBe(
          'Entrar de novo'
        );
        expect(wrapper.find('[data-ia-aviso-ig-liberacao]').exists()).toBe(
          false
        );

        const abrirLiberacao = wrapper.find(
          '[data-ia-aviso-ig-abrir-liberacao]'
        );
        expect(abrirLiberacao.text()).toBe(
          'Entrei com o @corretora e mesmo assim não deu'
        );
        await abrirLiberacao.trigger('click');
        expect(abrirLiberacao.attributes('aria-expanded')).toBe('true');
        expect(
          wrapper.find('[data-ia-aviso-ig-liberacao] [data-ia-pedido]').exists()
        ).toBe(true);

        await wrapper.find('[data-ia-aviso-ig-entrar]').trigger('click');
        await flushPromises();
        expect(assign).toHaveBeenCalledWith('https://instagram.example/login');
      });

      it('sem o @ da caixa: o texto não inventa nome, e o e-mail leva o id da caixa', async () => {
        caixas.porId = {};
        rota.query = { conexao: 'ok' };
        semLista('needs_permission');
        const wrapper = await montar({ instagramInboxId: 7 });

        expect(aviso(wrapper).text()).toContain(
          'Falta um passo: liberar o seu Instagram'
        );
        await wrapper.find('[data-ia-pedido-botao]').trigger('click');
        expect(decodeURIComponent(abrir.mock.calls[0][0])).toContain(
          'Instagram: a caixa 7'
        );
      });

      it('sem o e-mail do atendimento na instalação: a frase pronta para copiar, sem prometer resposta', async () => {
        config.atual = {};
        rota.query = { conexao: 'ok' };
        rota.params = { accountId: '24' };
        semLista('needs_permission');
        const wrapper = await montar({ instagramInboxId: 7 });

        expect(wrapper.find('[data-ia-aviso-ig-texto]').text()).toBe(
          AVISO.EM_TESTE.TEXTO_SEM_EMAIL
        );
        expect(wrapper.find('[data-ia-pedido-frase]').text()).toBe(
          'Liberar o Instagram @corretora na leitura de comentários (conta 24).'
        );
        // Sem canal de verdade, nada de "Ver a ajuda": a frase pronta é a ação.
        expect(wrapper.find('[data-ia-pedido-botao]').exists()).toBe(false);
        expect(wrapper.find('[data-ia-pedido-copiar]').text()).toBe(
          'Copiar a frase'
        );
        expect(abrir).not.toHaveBeenCalled();
      });

      it('o link do login não veio: a Meta fora tenta de novo sozinha (3 s e 1 min); a recusa do servidor vira o pedido de ajuda', async () => {
        vi.useFakeTimers();
        try {
          const foraDoAr = {
            response: { status: 422, data: { error_code: 'meta_unavailable' } },
          };
          instagramClient.generateAuthorization
            .mockRejectedValueOnce(foraDoAr)
            .mockRejectedValueOnce(new Error('Network Error'))
            .mockRejectedValueOnce(foraDoAr)
            .mockRejectedValueOnce(new Error('Network Error'))
            .mockRejectedValueOnce({
              response: { status: 403, data: { error_code: 'forbidden' } },
            });
          semLista('needs_login');
          const wrapper = await montar({ instagramInboxId: 7 });

          await wrapper.find('[data-ia-aviso-ig-entrar]').trigger('click');
          await vi.advanceTimersByTimeAsync(3000);
          await flushPromises();
          expect(instagramClient.generateAuthorization).toHaveBeenCalledTimes(
            2
          );
          expect(wrapper.find('[data-ia-aviso-ig-erro]').text()).toBe(
            'O Instagram não respondeu. Tento de novo sozinho em 1 minuto; se preferir, toque em “Entrar no Instagram”.'
          );

          // A do minuto, sem toque: falhou de novo, e a pessoa decide quando.
          await vi.advanceTimersByTimeAsync(60000 + 3000);
          await flushPromises();
          expect(instagramClient.generateAuthorization).toHaveBeenCalledTimes(
            4
          );
          expect(wrapper.find('[data-ia-aviso-ig-erro]').text()).toBe(
            'O Instagram continua sem responder. Toque em “Entrar no Instagram” daqui a pouco.'
          );

          await wrapper.find('[data-ia-aviso-ig-entrar]').trigger('click');
          await flushPromises();
          expect(wrapper.find('[data-ia-aviso-ig-erro]').exists()).toBe(false);
          expect(aviso(wrapper).text()).toContain(AVISO.SUPORTE.TITULO);
          expect(wrapper.find('[data-ia-aviso-ig-texto]').text()).toBe(
            AVISO.SUPORTE.TEXTO
          );
          // Entrar de novo não resolve: o pedido de ajuda é o passo, e o botão de entrar sai.
          expect(wrapper.find('[data-ia-aviso-ig-entrar]').exists()).toBe(
            false
          );
          expect(
            wrapper
              .find('[data-ia-aviso-ig] [data-ia-pedido]')
              .attributes('data-caso')
          ).toBe('LOGIN');
          expect(useAlert).not.toHaveBeenCalled();
          expect(assign).not.toHaveBeenCalled();
        } finally {
          vi.useRealTimers();
        }
      });

      it('dois toques no botão: um login só', async () => {
        instagramClient.generateAuthorization.mockReturnValue(
          new Promise(() => {})
        );
        semLista('needs_login');
        const wrapper = await montar({ instagramInboxId: 7 });

        const botao = wrapper.find('[data-ia-aviso-ig-entrar]');
        await botao.trigger('click');
        await botao.trigger('click');
        expect(instagramClient.generateAuthorization).toHaveBeenCalledTimes(1);
      });
    });

    it('a permissão foi retirada: o mesmo aviso, com o texto da permissão', async () => {
      ligado([esperando()]);
      recusa(422, 'needs_permission');
      const wrapper = await montar();

      await chamar(wrapper);

      expect(wrapper.find('[data-ia-private-connection]').text()).toContain(
        'A mensagem para @rany não foi: o Instagram pediu sua autorização de novo. Toque em “Conectar o Instagram” e aceite tudo.'
      );
    });

    it('vários pedidos recusados pela conexão: o aviso conta quantas pessoas ficaram sem a mensagem', () => {
      const estado = autor => ({
        fase: 'recusou',
        erro: 'needs_login',
        autor,
        network: 'instagram',
      });
      const wrapper = mount(CuidarLigado, {
        props: {
          data: painel({
            care: 'on',
            to_see: [esperando(), esperando({ id: 'c-2', author: 'ana' })],
          }),
          canManage: true,
          privados: { 'c-1': estado('rany'), 'c-2': estado('ana') },
        },
        global: {
          plugins: [
            createI18n({
              legacy: false,
              locale: 'pt_BR',
              messages: { pt_BR: ptBR },
            }),
          ],
          stubs: { 'router-link': { template: '<a><slot /></a>' } },
        },
      });
      montadas.push(wrapper);

      expect(wrapper.find('[data-ia-private-connection]').text()).toContain(
        'As mensagens para 2 pessoas não foram: o Instagram desconectou. Toque em “Conectar o Instagram”.'
      );
    });

    it('quem não pode refazer a conexão dos Anúncios vê a quem pedir, sem o botão', async () => {
      chaves.faltam = ['meta_ads_manage'];
      ligado([esperando()]);
      recusa(422, 'not_connected');
      const wrapper = await montar();

      await chamar(wrapper);

      const aviso = wrapper.find('[data-ia-private-connection]');
      expect(aviso.text()).toContain('Peça a quem cuida da conta.');
      expect(wrapper.find('[data-ia-private-connect]').exists()).toBe(false);
    });

    it('passou de 7 dias: o aviso nomeia o botão que existe no cartão', async () => {
      ligado([esperando()]);
      recusa(422, 'too_old');
      const wrapper = await montar();
      ligado([esperando({ can_send_private: false })]);

      await chamar(wrapper);

      expect(wrapper.find('[data-ia-private-status="error"]').text()).toBe(
        'Passou de 7 dias e a Meta não deixa mais mandar no privado. Toque em “Ver no post” e responda no comentário.'
      );
      expect(wrapper.find('[data-ia-send-private]').exists()).toBe(false);
    });

    it('o comentário já foi respondido e saiu da lista: o aviso fixo diz, e não morre com o cartão', async () => {
      ligado([esperando()]);
      recusa(422, 'not_waiting');
      const wrapper = await montar();
      ligado([]);

      await chamar(wrapper);

      expect(wrapper.find('[data-ia-private-notice="sumiu"]').text()).toBe(
        'Esse comentário não precisa mais de você: já foi respondido ou apagado.'
      );
    });

    it('erro do servidor não vira "confira a internet"', async () => {
      ligado([esperando()]);
      recusa(500, undefined);
      const wrapper = await montar();

      await chamar(wrapper);

      expect(wrapper.find('[data-ia-private-status="error"]').text()).toBe(
        'Deu um problema do nosso lado. Toque em “Tentar de novo”; se continuar, fale com o suporte.'
      );
      expect(wrapper.find('[data-ia-send-private]').text()).toBe(
        'Tentar de novo'
      );
    });

    it('segundo toque: enquanto o pedido vai, o botão fica desligado e nada é pedido de novo', async () => {
      ligado([esperando()]);
      let responder;
      ComentariosIaAPI.mandarPrivado.mockReturnValue(
        new Promise(resolve => {
          responder = resolve;
        })
      );
      const wrapper = await montar();

      await wrapper.find('[data-ia-send-private]').trigger('click');
      await wrapper.find('[data-ia-private-confirm]').trigger('click');
      await flushPromises();
      expect(
        wrapper.find('[data-ia-send-private]').attributes('disabled')
      ).toBeDefined();
      await wrapper.find('[data-ia-private-confirm]').trigger('click');
      expect(ComentariosIaAPI.mandarPrivado).toHaveBeenCalledTimes(1);

      responder({ data: { queued: true } });
      await flushPromises();
      expect(ComentariosIaAPI.mandarPrivado).toHaveBeenCalledTimes(1);
    });
  });

  // #2520: sem o post por dentro (seus_posts_comentarios), não há onde responder: o "Ver no post" some.
  it('sem poder abrir o post (canReply falso): o comentário fica sem "Ver no post"', async () => {
    ComentariosIaAPI.getCuidado.mockResolvedValue({
      data: painel({
        care: 'on',
        to_see: [
          {
            id: 'c-1',
            network: 'instagram',
            author: 'ana',
            text: 'Péssimo',
            kind: 'complaint',
          },
        ],
      }),
    });
    const wrapper = await montar({ canReply: false });

    expect(wrapper.text()).toContain('Péssimo');
    expect(wrapper.find('[data-ia-reply-comment]').exists()).toBe(false);
  });

  it('o que a IA leu depois de ligar e não era o caso fica em "Esperando você", não nos antigos', async () => {
    ComentariosIaAPI.getCuidado.mockResolvedValue({
      data: painel({
        care: 'on',
        para_quem: 'Quem pedir o link',
        to_see: [
          {
            id: 'c-1',
            network: 'instagram',
            author: 'ana',
            text: 'Link?',
            kind: 'waiting',
          },
          {
            id: 'c-4',
            network: 'instagram',
            author: 'cris',
            text: 'Lindo!',
            kind: 'skipped',
          },
        ],
      }),
    });
    const wrapper = await montar();

    expect(wrapper.find('[data-ia-to-see="waiting"]').text()).toContain(
      'Lindo!'
    );
    expect(wrapper.find('[data-ia-to-see="before"]').text()).not.toContain(
      'Lindo!'
    );
  });

  it('"pode ter saído" e "não cuidei" ficam em "Esperando você", com o porquê; o primeiro em destaque', async () => {
    ComentariosIaAPI.getCuidado.mockResolvedValue({
      data: painel({
        care: 'on',
        para_quem: 'Quem pedir o link',
        to_see: [
          {
            id: 'c-5',
            network: 'instagram',
            author: 'bia',
            text: 'Preço?',
            kind: 'unsure',
          },
          {
            id: 'c-6',
            network: 'instagram',
            author: 'leo',
            text: 'Hmm',
            kind: 'unread',
          },
        ],
      }),
    });
    const wrapper = await montar();
    const esperando = wrapper.find('[data-ia-to-see="waiting"]');

    expect(esperando.text()).toContain(
      'Não sei se o privado saiu: a Meta não respondeu.'
    );
    expect(esperando.text()).toContain('Não cuidei deste comentário.');
    expect(
      wrapper.find('[data-ia-to-see-row="unsure"] .text-n-amber-11').exists()
    ).toBe(true);
    expect(
      wrapper.find('[data-ia-to-see-row="unread"] .text-n-amber-11').exists()
    ).toBe(false);
  });

  it('#2519 · a IA não pegou em 10 min: "não vi a tempo", em destaque, com há quanto tempo a pessoa espera', async () => {
    ComentariosIaAPI.getCuidado.mockResolvedValue({
      data: painel({
        care: 'on',
        para_quem: 'Quem pedir o link',
        to_see: [
          {
            id: 'c-7',
            network: 'instagram',
            author: 'fabi',
            text: 'Qual o valor com desconto?',
            kind: 'not_caught',
            created_time: new Date(Date.now() - 3 * 3600 * 1000).toISOString(),
          },
        ],
      }),
    });
    const wrapper = await montar();
    const linha = wrapper.find('[data-ia-to-see-row="not_caught"]');

    expect(linha.text()).toContain('Não vi este comentário a tempo.');
    expect(linha.find('.text-n-amber-11').exists()).toBe(true);
    expect(linha.find('[data-ia-quando]').text()).toBe('há 3 horas');
  });

  it('ligado: resultado, pausar e, no grupo dos antigos, ler e mandar', async () => {
    ComentariosIaAPI.getCuidado.mockResolvedValue({
      data: painel({
        care: 'on',
        para_quem: 'Quem pedir o link',
        results: { sent: 2, replied: 1, skipped: 0 },
        unanswered: 2,
        to_see: [
          {
            id: 'c-1',
            network: 'instagram',
            author: 'ana',
            text: 'Link?',
            kind: 'waiting',
          },
          {
            id: 'c-2',
            network: 'instagram',
            author: 'bia',
            text: 'Péssimo',
            kind: 'complaint',
            conversation_path: '/app/accounts/1/conversations/9',
          },
        ],
        hidden: [
          { id: 'c-3', network: 'instagram', author: 'x', text: 'golpe' },
        ],
      }),
    });
    ComentariosIaAPI.saveCuidado.mockResolvedValue({
      data: painel({ care: 'paused' }),
    });
    ComentariosIaAPI.lerAntigos.mockResolvedValue({ data: { queued: 2 } });
    const wrapper = await montar();

    expect(wrapper.find('[data-ia-result]').text()).toBe(
      '2 receberam no privado · 1 respondeu'
    );
    expect(wrapper.find('[data-ia-to-see="before"]').exists()).toBe(true);
    expect(wrapper.find('[data-ia-to-see="hidden"]').text()).toContain('golpe');

    await wrapper.find('[data-ia-open-inbox]').trigger('click');
    expect(push).toHaveBeenCalledWith('/app/accounts/1/conversations/9');

    await wrapper.find('[data-ia-old-confirm]').trigger('click');
    await flushPromises();
    expect(ComentariosIaAPI.lerAntigos).toHaveBeenCalledWith(target);

    await wrapper.find('[data-ia-pause]').trigger('click');
    await flushPromises();
    expect(ComentariosIaAPI.saveCuidado.mock.lastCall[1].status).toBe('paused');
    expect(wrapper.find('[data-ia-on]').attributes('data-ia-care')).toBe(
      'paused'
    );
  });

  describe('ligado com a resposta no comentário (#3306)', () => {
    const comComentario = (extra = {}) =>
      painel({ care: 'on', modes: ['comment'], ...extra });
    const ver = async extra => {
      ComentariosIaAPI.getCuidado.mockResolvedValue({
        data: comComentario(extra),
      });
      return montar();
    };

    it('só no comentário: quantas perguntas respondi, quem responde, e nada do privado', async () => {
      const wrapper = await ver({
        results: { sent: 0, replied: 0, public: 3, skipped: 0 },
      });

      expect(wrapper.find('[data-ia-result-public]').text()).toBe(
        '3 perguntas respondidas no comentário'
      );
      expect(wrapper.find('[data-ia-result]').exists()).toBe(false);
      expect(wrapper.find('[data-ia-badge-modo]').text()).toBe(
        'Respondo no comentário'
      );
      expect(wrapper.find('[data-ia-on-quem]').text()).toContain(
        'Quem responde: Ana'
      );
    });

    it('o que ficou de fora diz o motivo certo, e os antigos oferecem "Ler e responder"', async () => {
      const item = (id, kind) => ({
        id,
        kind,
        network: 'instagram',
        author: 'ana',
        text: 'Oi',
      });
      const wrapper = await ver({
        unanswered: 1,
        to_see: [
          item('1', 'kept'),
          item('2', 'skipped'),
          item('3', 'waiting'),
          item('4', 'older'),
        ],
      });
      const linha = kind =>
        wrapper.find(`[data-ia-to-see-row="${kind}"]`).text();

      expect(linha('kept')).toContain('Não soube responder');
      expect(linha('skipped')).toContain('Não era pergunta');
      // O elogio não espera ninguém: sai de "Esperando você" e fica no grupo dele.
      expect(wrapper.find('[data-ia-to-see="waiting"]').text()).toContain(
        'Esperando você (1)'
      );
      expect(wrapper.find('[data-ia-to-see="left"]').text()).toContain(
        'Não precisavam de resposta (1)'
      );
      expect(linha('older')).toContain('Mais de 7 dias: não respondo mais');
      expect(wrapper.find('[data-ia-read-old]').text()).toBe('Ler e responder');
    });

    it('com as duas opções ligadas, uma etiqueta para cada', async () => {
      const wrapper = await ver({ modes: ['comment', 'private'] });

      expect(
        wrapper.findAll('[data-ia-badge-modo]').map(selo => selo.text())
      ).toEqual(['Respondo no comentário', 'Chamo no privado']);
    });

    it('o agente parou depois de ligar: "Sem responder", com o caminho para religar', async () => {
      const wrapper = await ver({
        responders: [rede({ motivo: 'porta_parada' })],
      });

      expect(wrapper.find('[data-ia-badge]').text()).toBe('Sem responder');
      expect(wrapper.find('[data-ia-on-abrir]').text()).toContain('Ana');
    });

    it('a Página sem o privado: os antigos são lidos no comentário; só no privado, não há o que fazer com eles', async () => {
      const antigos = {
        private_available: false,
        unanswered: 2,
        to_see: [
          {
            id: '1',
            kind: 'waiting',
            network: 'facebook',
            author: 'Ana',
            text: 'Oi',
          },
        ],
      };
      ComentariosIaAPI.saveCuidado.mockResolvedValue({
        data: comComentario(antigos),
      });
      ComentariosIaAPI.getCuidado.mockResolvedValue({
        data: painel({ ...antigos, modes: [], para_quem: '' }),
      });
      const novo = await montar();
      await novo.find('[data-ia-dono-next]').trigger('click');
      await flushPromises();
      expect(novo.find('[data-ia-dono-old-note]').exists()).toBe(true);

      ComentariosIaAPI.getCuidado.mockResolvedValue({
        data: painel({ ...antigos, modes: ['private'] }),
      });
      const soPrivado = await montar();
      await soPrivado.find('[data-ia-dono-next]').trigger('click');
      await flushPromises();
      expect(soPrivado.find('[data-ia-dono-old-note]').exists()).toBe(false);
    });

    it('o agente parou com o privado ligado: a mensagem do dono ainda sai, e o selo não diz que parou', async () => {
      const wrapper = await ver({
        modes: ['comment', 'private'],
        responders: [rede({ motivo: 'porta_parada' })],
      });

      expect(wrapper.find('[data-ia-badge]').text()).toBe(
        'Cuidando dos comentários'
      );
      expect(wrapper.find('[data-ia-on-quem]').text()).toContain(
        'não está respondendo agora'
      );
    });

    it('quem não abre Agentes lê que o agente parou, sem o caminho para religar', async () => {
      chaves.faltam = ['autonomia_manage', 'autonomia_view'];
      const wrapper = await ver({
        responders: [rede({ motivo: 'porta_parada' })],
      });

      expect(wrapper.find('[data-ia-on-abrir]').exists()).toBe(false);
      expect(wrapper.find('[data-ia-on-quem]').text()).toContain(
        'Peça a quem cuida da conta.'
      );
    });

    it('quem mudava um cuidado ligado e criou o agente volta para a mudança, com ele escolhido', async () => {
      rota.query = { novo: '1', agente: '7', modos: 'comment' };
      const wrapper = await ver();

      expect(wrapper.find('[data-ia-dono]').exists()).toBe(true);
      expect(wrapper.find('[data-ia-quem]').text()).toContain('Bia');
    });

    it('quem traz um agente que já existe para um cuidado ligado abre na mudança, com ele escolhido', async () => {
      rota.query = { agente: '7' };
      const wrapper = await ver();

      expect(wrapper.find('[data-ia-dono]').exists()).toBe(true);
      expect(wrapper.find('[data-ia-quem]').text()).toContain('Bia');
      expect(wrapper.text()).not.toContain('Agente criado');
    });

    it('quem criou e ligou em Agentes chega com o "Pronto", e o endereço perde as marcas', async () => {
      rota.query = { perfil: 'instagram-7', agente: '7', ligou: '1' };
      const wrapper = await ver();

      expect(wrapper.find('[data-ia-dono]').exists()).toBe(false);

      expect(wrapper.find('[data-ia-started]').text()).toContain(
        'Vou responder as perguntas no próprio comentário'
      );
      expect(replace).toHaveBeenCalledWith({
        query: { perfil: 'instagram-7' },
      });
    });
  });

  // #3314: o botão do fim diz o que acontece com o post pausado.
  describe('mudar um post pausado', () => {
    const irAoFim = async () => {
      ComentariosIaAPI.getCuidado.mockResolvedValue({
        data: painel({ care: 'paused', message: 'Oi!', para_quem: 'Todos' }),
      });
      ComentariosIaAPI.previa.mockResolvedValue({ data: null });
      ComentariosIaAPI.saveCuidado.mockImplementation((_, { status }) =>
        Promise.resolve({ data: painel({ care: status }) })
      );
      const wrapper = await montar();
      await wrapper.find('[data-ia-change]').trigger('click');
      await wrapper.find('[data-ia-dono-next]').trigger('click');
      await wrapper.find('[data-ia-dono-next]').trigger('click');
      await flushPromises();
      return wrapper;
    };

    it.each([
      ['data-ia-dono-start', 'Guardar e voltar a cuidar', 'on', 'voltei'],
      [
        'data-ia-dono-guardar-pausado',
        'Guardar e deixar pausado',
        'paused',
        'guardei as mudanças',
      ],
    ])('%s: "%s" deixa %s', async (botao, rotulo, status, aviso) => {
      const wrapper = await irAoFim();
      expect(wrapper.find(`[${botao}]`).text()).toBe(rotulo);

      await wrapper.find(`[${botao}]`).trigger('click');
      await flushPromises();

      expect(ComentariosIaAPI.saveCuidado.mock.lastCall[1].status).toBe(status);
      expect(useAlert).toHaveBeenCalledWith(expect.stringContaining(aviso));
      expect(wrapper.find('[data-ia-on]').attributes('data-ia-care')).toBe(
        status
      );
    });
  });

  // #4039: ligar o privado a partir de quem pediu o material não manda nada a quem já pediu: a tela diz, sem prazo para ler.
  it.each([
    ['on', '1 pessoa ainda não recebeu o material'],
    ['paused', 'Voltar a cuidar'],
  ])(
    'ligado o privado com o cuidado em %s, a tela mostra: %s',
    async (care, texto) => {
      const pediu = {
        id: '1',
        kind: 'material',
        network: 'instagram',
        author: 'ana',
        text: 'TIME',
        can_send_private: false,
        can_turn_on_private: true,
      };
      const so = { message: 'Oi!', para_quem: 'Todos', modes: ['comment'] };
      ComentariosIaAPI.getCuidado.mockResolvedValue({
        data: painel({ ...so, care, to_see: [pediu] }),
      });
      ComentariosIaAPI.previa.mockResolvedValue({ data: null });
      ComentariosIaAPI.saveCuidado.mockResolvedValue({
        data: painel({
          ...so,
          care,
          modes: ['comment', 'private'],
          to_see: [
            {
              ...pediu,
              kind: care === 'on' ? 'material_pending' : 'material_paused',
              can_send_private: care === 'on',
              can_turn_on_private: false,
            },
          ],
        }),
      });
      const wrapper = await montar();
      await wrapper.find('[data-ia-turn-on-private]').trigger('click');
      await wrapper.find('[data-ia-dono-next]').trigger('click');
      await wrapper.find('[data-ia-dono-next]').trigger('click');
      await flushPromises();
      await wrapper
        .find(
          care === 'on'
            ? '[data-ia-dono-start]'
            : '[data-ia-dono-guardar-pausado]'
        )
        .trigger('click');
      await flushPromises();

      expect(ComentariosIaAPI.saveCuidado.mock.lastCall[1].quem.modes).toEqual([
        'comment',
        'private',
      ]);
      expect(wrapper.find('[data-ia-to-see="waiting"]').text()).toContain(
        texto
      );
    }
  );

  // #3306: o post ligado que só manda para quem segue.
  describe('ligado só para quem segue', () => {
    const ligado = (extra = {}) =>
      painel({
        care: 'on',
        modes: ['comment', 'private'],
        delivery: 'followers',
        follow_available: true,
        results: {
          sent: 41,
          replied: 3,
          public: 0,
          skipped: 0,
          path: { asked: 41, tapped: 33, received: 29, new_followers: 18 },
        },
        ...extra,
      });

    it('mostra os seguidores novos e onde cada pessoa está no caminho', async () => {
      ComentariosIaAPI.getCuidado.mockResolvedValue({ data: ligado() });
      const wrapper = await montar();

      const resultado = wrapper.find('[data-ia-caminho-resultado]').text();
      expect(resultado).toContain('18 pessoas novas te seguindo');
      expect(resultado).toContain('4 pessoas tocaram e ainda não receberam');
      expect(wrapper.find('[data-ia-result]').exists()).toBe(false);
      expect(
        wrapper.findAll('[data-ia-badge-modo]').map(selo => selo.text())
      ).toEqual(['Respondo no comentário', 'Só mando para quem te segue']);
    });

    it('sem seguidor novo, diz quantas receberam, sem prometer seguidor', async () => {
      ComentariosIaAPI.getCuidado.mockResolvedValue({
        data: ligado({
          results: {
            sent: 5,
            path: { asked: 5, tapped: 2, received: 2, new_followers: 0 },
          },
        }),
      });
      const wrapper = await montar();

      const resultado = wrapper.find('[data-ia-caminho-resultado]').text();
      expect(resultado).toContain('2 pessoas receberam a sua mensagem');
      expect(resultado).not.toContain('te seguindo');
    });

    it('os antigos: a pergunta diz que vai o botão antes da mensagem', async () => {
      ComentariosIaAPI.getCuidado.mockResolvedValue({
        data: ligado({ modes: ['private'], unanswered: 2 }),
      });
      const wrapper = mount(CuidarComentarios, {
        props: { target, canManage: true },
        global: {
          plugins: [
            createI18n({
              legacy: false,
              locale: 'pt_BR',
              messages: { pt_BR: ptBR },
            }),
          ],
          stubs: {
            'router-link': true,
            Dialog: {
              props: ['description'],
              template: '<p>{{ description }}</p>',
            },
          },
        },
      });
      montadas.push(wrapper);
      await flushPromises();

      expect(wrapper.text()).toContain('mando o botão para quem pediu');
    });
  });

  it('sem can_manage: mostra o estado, sem pausar, mudar nem ler e mandar', async () => {
    ComentariosIaAPI.getCuidado.mockResolvedValue({
      data: painel({
        care: 'on',
        para_quem: 'Quem pedir o link',
        unanswered: 2,
        to_see: [
          {
            id: 'c-1',
            network: 'instagram',
            author: 'ana',
            text: 'Link?',
            kind: 'waiting',
          },
        ],
      }),
    });
    const wrapper = await montar({ canManage: false });

    expect(wrapper.find('[data-ia-on]').exists()).toBe(true);
    expect(wrapper.find('[data-ia-pause]').exists()).toBe(false);
    expect(wrapper.find('[data-ia-change]').exists()).toBe(false);
    expect(wrapper.find('[data-ia-read-old]').exists()).toBe(false);
  });

  it('desligado sem can_manage: diz o estado, sem os passos', async () => {
    ComentariosIaAPI.getCuidado.mockResolvedValue({ data: painel() });
    const wrapper = await montar({ canManage: false });

    expect(wrapper.find('[data-ia-off-readonly]').exists()).toBe(true);
    expect(wrapper.find('[data-ia-dono]').exists()).toBe(false);
  });

  it('erro ao ler: diz e oferece tentar de novo', async () => {
    ComentariosIaAPI.getCuidado
      .mockRejectedValueOnce(
        Object.assign(new Error('x'), { response: { status: 500 } })
      )
      .mockResolvedValueOnce({ data: painel() });
    const wrapper = await montar();

    expect(wrapper.find('[data-ia-error]').exists()).toBe(true);
    await wrapper.find('[data-ia-error] button').trigger('click');
    await flushPromises();
    expect(wrapper.find('[data-ia-dono]').exists()).toBe(true);
  });

  it('pergunta que era o caso, sem privado possível: em "Esperando você", com o porquê', async () => {
    ComentariosIaAPI.getCuidado.mockResolvedValue({
      data: painel({
        care: 'on',
        network: 'facebook',
        private_available: false,
        para_quem: 'Quem pedir o e-book',
        to_see: [
          {
            id: 'c-1',
            network: 'facebook',
            author: 'Carla',
            text: 'Quanto custa?',
            kind: 'no_private',
          },
        ],
      }),
    });
    const wrapper = await montar({ origin: 'anuncio' });

    expect(wrapper.find('[data-ia-to-see-row="no_private"]').text()).toContain(
      'Mandar no privado ainda não dá aqui: responda no comentário.'
    );
  });

  describe('#4009 · recado pessoal de quem é próximo', () => {
    let wrapper;
    const abrir = async (props, dados = {}) => {
      ComentariosIaAPI.getCuidado.mockResolvedValue({
        data: painel({
          care: 'on',
          network: 'instagram',
          private_available: true,
          ...dados,
          to_see: [
            {
              id: 'c-1',
              network: 'instagram',
              author: 'tia.lu',
              text: 'Saudade de vocês!',
              kind: 'close_person',
              can_send_private: false,
            },
          ],
        }),
      });
      wrapper = await montar(props);
      return wrapper.find('[data-ia-to-see-row="close_person"]');
    };

    it('fica com o dono, com um botão para responder, sem oferecer o material', async () => {
      const linha = await abrir({ origin: 'anuncio' });

      expect(linha.text()).toContain('Recado de alguém próximo.');
      expect(linha.find('[data-ia-send-private]').exists()).toBe(false);
      const responder = linha.find('[data-ia-reply-comment]');
      expect(responder.text()).toBe('Responder ao comentário');
      expect(responder.attributes('aria-label')).toBe(
        'Responder ao comentário: @tia.lu'
      );
      expect(linha.find('[data-ia-find-on-network]').exists()).toBe(false);

      // #4039: abre no comentário da pessoa, com a caixa de resposta pronta.
      await responder.trigger('click');
      expect(wrapper.findComponent(CuidarComentarios).emitted('reply')).toEqual(
        [[{ id: 'c-1', network: 'instagram', responder: true }]]
      );
    });

    it('sem o post por dentro, abre o post na rede', async () => {
      const link = 'https://www.instagram.com/p/abc/';
      const linha = await abrir({ canReply: false, post: { link } });

      const abrirNaRede = linha.find('[data-ia-open-in-app]');
      expect(abrirNaRede.text()).toBe('Responder no Instagram');
      expect(abrirNaRede.attributes('href')).toBe(link);
      expect(abrirNaRede.attributes('aria-label')).toBe(
        'Responder no Instagram: @tia.lu'
      );
      expect(linha.find('[data-ia-reply-comment]').exists()).toBe(false);
      expect(linha.find('[data-ia-find-on-network]').text()).toBe(
        'Procure por @tia.lu nos comentários.'
      );
    });

    it('com o post por dentro, não manda para a rede', async () => {
      const linha = await abrir({
        post: { link: 'https://www.instagram.com/p/abc/' },
      });

      expect(linha.find('[data-ia-open-in-app]').exists()).toBe(false);
      expect(linha.find('[data-ia-reply-comment]').text()).toBe(
        'Responder ao comentário'
      );
    });

    it('sem o post por dentro e sem o endereço dele, abre a rede', async () => {
      const linha = await abrir({ canReply: false });

      expect(linha.find('[data-ia-reply-comment]').exists()).toBe(false);
      expect(linha.find('[data-ia-find-on-network]').text()).toBe(
        'No Instagram, abra este post e procure por @tia.lu.'
      );
      const abrirARede = linha.find('[data-ia-open-in-app]');
      expect(abrirARede.text()).toBe('Abrir o Instagram');
      expect(abrirARede.attributes('href')).toBe('https://www.instagram.com/');
    });

    it('quem só vê: o que chegou antes de ligar não traz texto, só o comentário', async () => {
      const antes = {
        care: 'on',
        para_quem: 'Quem pedir o e-book',
        to_see: [
          {
            id: 'c-2',
            network: 'instagram',
            author: 'lu',
            text: 'Oi',
            kind: 'waiting',
          },
        ],
      };
      ComentariosIaAPI.getCuidado.mockResolvedValue({ data: painel(antes) });
      const motivo = tela =>
        tela.find('[data-ia-to-see="before"] [data-ia-reason]').exists();

      expect(motivo(await montar({ canManage: false }))).toBe(false);
      expect(motivo(await montar())).toBe(true);
    });

    it('quem só vê: em destaque, só a reclamação', async () => {
      const comentario = (id, kind) => ({
        id,
        network: 'instagram',
        author: 'lu',
        text: 'Oi',
        kind,
      });
      ComentariosIaAPI.getCuidado.mockResolvedValue({
        data: painel({
          care: 'on',
          para_quem: 'Quem pedir o e-book',
          to_see: [
            comentario('c-2', 'complaint'),
            comentario('c-3', 'not_caught'),
          ],
        }),
      });
      const tela = await montar({ canManage: false });
      const motivo = kind =>
        tela.find(`[data-ia-to-see-row="${kind}"] [data-ia-reason]`);

      expect(motivo('complaint').classes()).toContain('text-n-amber-11');
      expect(motivo('not_caught').classes()).toContain('text-n-slate-11');
      expect(motivo('not_caught').text()).toBe(
        'Não cheguei a ler este comentário.'
      );
    });

    it('quem só vê o cuidado não recebe o pedido de responder', async () => {
      const linha = await abrir({ canManage: false });

      expect(linha.find('[data-ia-reply-comment]').text()).toBe('Ver no post');
      expect(linha.find('[data-ia-reason]').text()).toBe(
        'Recado de alguém próximo.'
      );
      expect(wrapper.find('[data-ia-to-see="waiting"] h3').text()).toBe(
        'Esperando a equipe (1)'
      );

      await linha.find('[data-ia-reply-comment]').trigger('click');
      expect(wrapper.findComponent(CuidarComentarios).emitted('reply')).toEqual(
        [[{ id: 'c-1', network: 'instagram', responder: false }]]
      );
    });
  });

  it('#2307 · privado que a Meta recusou por permissão da Página: em "Esperando você", dizendo que a Meta não deixou', async () => {
    ComentariosIaAPI.getCuidado.mockResolvedValue({
      data: painel({
        care: 'on',
        network: 'facebook',
        private_available: true,
        para_quem: 'Quem pedir o e-book',
        to_see: [
          {
            id: 'c-1',
            network: 'facebook',
            author: 'Carla',
            text: 'Quanto custa?',
            kind: 'no_permission',
          },
        ],
      }),
    });
    const wrapper = await montar();

    expect(
      wrapper.find('[data-ia-to-see-row="no_permission"]').text()
    ).toContain(
      'A Meta não deixou mandar este privado pela Página: responda no comentário.'
    );
  });

  const falhaCom = (status, error) =>
    Object.assign(new Error('x'), { response: { status, data: { error } } });

  it.each([
    [422, 'no_post', 'não aparece numa rede'],
    [422, 'no_inbox', 'Conecte a caixa'],
    [422, 'needs_login', 'Entre de novo na Meta'],
    [404, 'ad_not_found', 'Não achei este anúncio'],
  ])(
    'erro %s %s: diz o motivo, sem "Tentar de novo" (tentar não cura)',
    async (status, codigo, texto) => {
      ComentariosIaAPI.getCuidado.mockRejectedValue(falhaCom(status, codigo));
      const wrapper = await montar({ origin: 'anuncio' });

      expect(wrapper.find('[data-ia-error]').text()).toContain(texto);
      expect(wrapper.find('[data-ia-error] button').exists()).toBe(false);
    }
  );

  it('erro 404 not_connected no anúncio: diz qual conexão caiu, com o botão que leva a ela', async () => {
    ComentariosIaAPI.getCuidado.mockRejectedValue(
      falhaCom(404, 'not_connected')
    );
    const wrapper = await montar({ origin: 'anuncio' });

    expect(wrapper.find('[data-ia-error]').exists()).toBe(false);
    expect(wrapper.find('[data-ia-painel-problem]').text()).toContain(
      'A conexão com os Anúncios da Meta caiu.'
    );
    await wrapper.find('[data-ia-painel-connect]').trigger('click');
    expect(push).toHaveBeenCalled();
  });

  it('Meta fora do ar: diz e oferece tentar de novo', async () => {
    ComentariosIaAPI.getCuidado.mockRejectedValue(
      falhaCom(422, 'meta_unavailable')
    );
    const wrapper = await montar({ origin: 'anuncio' });

    expect(wrapper.find('[data-ia-error]').text()).toContain(
      'A Meta não respondeu'
    );
    expect(wrapper.find('[data-ia-error] button').exists()).toBe(true);
  });

  it('no anúncio, o erro genérico não fala em "post"', async () => {
    ComentariosIaAPI.getCuidado.mockRejectedValue(
      Object.assign(new Error('x'), { response: { status: 500 } })
    );
    const wrapper = await montar({ origin: 'anuncio' });

    const texto = wrapper.find('[data-ia-error]').text();
    expect(texto).toContain('Não consegui ler o anúncio agora.');
    expect(texto).not.toContain('post');
  });

  it('Painel sem a lista (status needs_login): o aviso diz o motivo', async () => {
    ComentariosIaAPI.getCuidado.mockResolvedValue({
      data: painel({ care: 'on', para_quem: 'x', status: 'needs_login' }),
    });
    const wrapper = await montar({ origin: 'anuncio' });

    const aviso = wrapper.find('[data-ia-painel-problem]');
    expect(aviso.text()).toContain('Entre de novo na Meta');
    expect(aviso.find('button').exists()).toBe(false);
    expect(wrapper.find('[data-ia-on]').exists()).toBe(true);
  });

  it('Anúncios da Meta sem conexão: o aviso leva a conectar, ou diz a quem pedir', async () => {
    ComentariosIaAPI.getCuidado.mockResolvedValue({
      data: painel({ care: 'on', para_quem: 'x', status: 'not_connected' }),
    });
    const wrapper = await montar({ origin: 'anuncio' });
    expect(wrapper.find('[data-ia-painel-connect]').text()).toBe(
      'Conectar os Anúncios da Meta'
    );

    chaves.faltam = ['meta_ads_manage'];
    const semAcesso = await montar({ origin: 'anuncio' });
    expect(semAcesso.find('[data-ia-painel-connect]').exists()).toBe(false);
    expect(semAcesso.find('[data-ia-painel-problem]').text()).toContain(
      'Peça a quem cuida da conta'
    );
  });

  it('Painel sem a lista (Meta fora do ar): o aviso oferece tentar de novo', async () => {
    ComentariosIaAPI.getCuidado
      .mockResolvedValueOnce({
        data: painel({ care: 'on', status: 'meta_unavailable' }),
      })
      .mockResolvedValueOnce({ data: painel({ care: 'on', status: 'ready' }) });
    const wrapper = await montar({ origin: 'anuncio' });

    await wrapper.find('[data-ia-painel-problem] button').trigger('click');
    await flushPromises();
    expect(wrapper.find('[data-ia-painel-problem]').exists()).toBe(false);
  });

  // #2522: no anúncio nas duas redes, a falha numa não esconde a outra. A lista é a da rede que leu, e a tela diz qual
  // rede faltou e por quê.
  it('anúncio nas duas redes com o Facebook sem login: a lista do Instagram e o aviso do Facebook', async () => {
    ComentariosIaAPI.getCuidado.mockResolvedValue({
      data: painel({
        care: 'on',
        para_quem: 'x',
        network: 'both',
        status: 'ready',
        network_status: { instagram: 'ready', facebook: 'needs_login' },
      }),
    });
    const wrapper = await montar({ origin: 'anuncio' });

    const avisos = wrapper.findAll('[data-ia-rede-faltou]');
    expect(avisos).toHaveLength(1);
    expect(avisos[0].attributes('data-network')).toBe('facebook');
    expect(avisos[0].text()).toContain(
      'Só consegui ler os comentários do Instagram. Os do Facebook ficaram de fora.'
    );
    expect(avisos[0].text()).toContain('Entre de novo na Meta');
    expect(avisos[0].find('button').exists()).toBe(false);
    expect(wrapper.find('[data-ia-painel-problem]').exists()).toBe(false);
    expect(wrapper.find('[data-ia-on]').exists()).toBe(true);
  });

  it('rede que faltou por Meta fora do ar: o aviso oferece tentar de novo; as duas lidas, sem aviso', async () => {
    ComentariosIaAPI.getCuidado
      .mockResolvedValueOnce({
        data: painel({
          care: 'on',
          status: 'ready',
          network_status: { instagram: 'meta_unavailable', facebook: 'ready' },
        }),
      })
      .mockResolvedValueOnce({
        data: painel({
          care: 'on',
          status: 'ready',
          network_status: { instagram: 'ready', facebook: 'ready' },
        }),
      });
    const wrapper = await montar({ origin: 'anuncio' });

    const aviso = wrapper.find('[data-ia-rede-faltou]');
    expect(aviso.text()).toContain(
      'Só consegui ler os comentários do Facebook'
    );
    await aviso.find('button').trigger('click');
    await flushPromises();
    expect(wrapper.find('[data-ia-rede-faltou]').exists()).toBe(false);
  });

  it('rede que faltou por um código que a tela não conhece: o aviso sem o genérico do anúncio, com tentar de novo', async () => {
    ComentariosIaAPI.getCuidado.mockResolvedValue({
      data: painel({
        care: 'on',
        status: 'ready',
        network_status: { instagram: 'ready', facebook: 'meta_refused' },
      }),
    });
    const wrapper = await montar({ origin: 'anuncio' });

    const aviso = wrapper.find('[data-ia-rede-faltou]');
    expect(aviso.text()).toContain('Os do Facebook ficaram de fora.');
    expect(aviso.text()).not.toContain('Não consegui ler o anúncio agora');
    expect(aviso.find('button').exists()).toBe(true);
  });

  it('desligado e sem poder ligar: nenhuma lista na tela, nenhum aviso de rede', async () => {
    ComentariosIaAPI.getCuidado.mockResolvedValue({
      data: painel({
        care: 'off',
        status: 'ready',
        network_status: { instagram: 'ready', facebook: 'needs_login' },
      }),
    });
    const wrapper = await montar({ origin: 'anuncio', canManage: false });

    expect(wrapper.find('[data-ia-off-readonly]').exists()).toBe(true);
    expect(wrapper.find('[data-ia-rede-faltou]').exists()).toBe(false);
  });

  it('desligado e com poder ligar: o aviso de rede continua, porque o "Ler e mandar" conta só a rede que leu', async () => {
    ComentariosIaAPI.getCuidado.mockResolvedValue({
      data: painel({
        care: 'off',
        status: 'ready',
        network_status: { instagram: 'ready', facebook: 'needs_login' },
      }),
    });
    const wrapper = await montar({ origin: 'anuncio' });

    expect(wrapper.find('[data-ia-off-readonly]').exists()).toBe(false);
    expect(wrapper.find('[data-ia-rede-faltou]').exists()).toBe(true);
  });
});
