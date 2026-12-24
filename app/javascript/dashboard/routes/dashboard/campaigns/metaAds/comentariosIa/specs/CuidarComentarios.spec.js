import { flushPromises, mount } from '@vue/test-utils';
import { ref } from 'vue';
import { createI18n } from 'vue-i18n';
import ptBR from 'dashboard/i18n/locale/pt_BR/metaAdsComentariosIa.json';
import ComentariosIaAPI from 'dashboard/api/comentariosIa';
import { useAlert } from 'dashboard/composables';
import SeusPostsAPI from 'dashboard/api/seusPosts';
import instagramClient from 'dashboard/api/channel/instagramClient';
import FBChannel from 'dashboard/api/channel/fbChannel';
import CuidarComentarios from '../CuidarComentarios.vue';
import { SO_SEGUIDOR } from '../caminhoDoPrivado';
import { ESPERA_DO_PRIVADO } from '../useCuidado';
import { painelDoCuidado, rede } from './painelDoCuidado';

// #2212, #4059: a tela de cuidar com o Painel do servidor. Desligado, os passos do dono; ligado, quem espera e o que cada toque faz.
// Sem can_manage, o estado aparece sem nenhum botão de escrita.
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/api/seusPosts', () => ({
  default: { reply: vi.fn(), hide: vi.fn() },
}));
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
    if (nome === 'getCurrentUser') return { value: { available_name: 'Ana' } };
    if (nome === 'accounts/getAccount')
      return { value: () => ({ name: 'Corretora Exemplo' }) };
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
    props: { target, canManage: true, ...props },
    global: {
      plugins: [
        createI18n({
          legacy: false,
          locale: 'pt_BR',
          messages: { pt_BR: ptBR },
        }),
      ],
      stubs: {
        teleport: true,
      },
    },
  });
  montadas.push(wrapper);
  await flushPromises();
  return wrapper;
};

HTMLDialogElement.prototype.showModal = vi.fn();
HTMLDialogElement.prototype.close = vi.fn();
const topo = wrapper => wrapper.find('[data-heroi]').text();
const recado = wrapper => wrapper.find('[data-ia-recado]').text();

describe('CuidarComentarios (#2212)', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    rota.query = {};
    rota.params = {};
    chaves.faltam = [];
    jornada.conecta = true;
    caixas.porId = {};
    window.sessionStorage.clear();
    window.localStorage.removeItem('cuidado-mensagem-sem-material');
    facebook.preloadSdk.mockResolvedValue();
    facebook.login.mockResolvedValue('token-da-pessoa');
    FBChannel.reauthorizeFacebookPage.mockResolvedValue({});
  });
  afterEach(() => {
    montadas.splice(0).forEach(wrapper => wrapper.unmount());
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
    expect(wrapper.find('[data-ia-dono]').exists()).toBe(false);
    expect(recado(wrapper)).toBe('Pronto. Ana já cuida dos comentários novos.');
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

  describe('mandar no privado (#3489, #4059)', () => {
    const esperando = (extra = {}) => ({
      id: 'c-1',
      network: 'instagram',
      author: 'rany',
      text: 'Music',
      kind: 'material_pending',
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
      await wrapper.find('[data-ia-botao]').trigger('click');
      await wrapper.find('[data-ia-mandar-confirmar]').trigger('click');
      await flushPromises();
    };

    const janela = wrapper => wrapper.find('[data-ia-mandar]');

    it('mostra a mensagem antes; só "Mandar" pede o envio, e a linha do alto diz para quem está indo e quem recebeu', async () => {
      vi.useFakeTimers();
      try {
        ligado([esperando()], {
          modes: ['comment', 'private'],
          message: 'Oi! O catálogo está aqui.',
        });
        aceito();
        const wrapper = await montar();
        expect(topo(wrapper)).toContain(
          'Uma pessoa ainda não recebeu o material'
        );
        const botao = wrapper.find('[data-ia-botao]');
        expect(botao.text()).toBe('Mandar no privado');

        await botao.trigger('click');
        expect(janela(wrapper).text()).toContain('@rany recebe assim:');
        expect(janela(wrapper).text()).toContain('Oi! O catálogo está aqui.');
        expect(janela(wrapper).text()).toContain(
          'No comentário aparece algo como: “Te mandei no privado!”'
        );
        expect(ComentariosIaAPI.mandarPrivado).not.toHaveBeenCalled();

        await wrapper.find('[data-ia-mandar-confirmar]').trigger('click');
        await flushPromises();
        expect(ComentariosIaAPI.mandarPrivado).toHaveBeenCalledWith(
          target,
          'c-1'
        );
        expect(janela(wrapper).exists()).toBe(false);
        expect(recado(wrapper)).toBe('Mandando para @rany. Chega em 1 minuto.');
        // Quem já está recebendo sai da fila.
        expect(wrapper.find('[data-ia-primeira]').exists()).toBe(false);

        ligado([], { modes: ['comment', 'private'] });
        await vi.advanceTimersByTimeAsync(ESPERA_DO_PRIVADO.cada);
        await flushPromises();
        expect(recado(wrapper)).toBe('Pronto. @rany recebeu.');
      } finally {
        vi.useRealTimers();
      }
    });

    it('o servidor recusou por algo que passa: a janela fica, com o mesmo botão para tentar de novo', async () => {
      ligado([esperando()]);
      recusa(422, 'meta_unavailable');
      const wrapper = await montar();
      await chamar(wrapper);

      expect(wrapper.find('[data-ia-mandar-erro]').text()).toBe(
        'Não saiu. Toque em Mandar de novo. Ninguém recebe duas vezes.'
      );
      aceito();
      const confirmar = wrapper.find('[data-ia-mandar-confirmar]');
      expect(confirmar.text()).toBe('Mandar de novo');
      await confirmar.trigger('click');
      await flushPromises();
      expect(janela(wrapper).exists()).toBe(false);
    });

    it('a pessoa já foi respondida e saiu da lista: a janela fecha, e a linha do alto diz', async () => {
      ligado([esperando()]);
      recusa(422, 'not_waiting');
      const wrapper = await montar();
      await wrapper.find('[data-ia-botao]').trigger('click');
      ligado([]);
      await wrapper.find('[data-ia-mandar-confirmar]').trigger('click');
      await flushPromises();

      expect(janela(wrapper).exists()).toBe(false);
      expect(recado(wrapper)).toBe(
        'Tudo certo. @rany não precisa mais de resposta.'
      );
    });

    it('dois toques: um pedido só', async () => {
      ligado([esperando()]);
      ComentariosIaAPI.mandarPrivado.mockReturnValue(new Promise(() => {}));
      const wrapper = await montar();
      await wrapper.find('[data-ia-botao]').trigger('click');
      const confirmar = wrapper.find('[data-ia-mandar-confirmar]');
      await confirmar.trigger('click');
      await confirmar.trigger('click');
      expect(ComentariosIaAPI.mandarPrivado).toHaveBeenCalledTimes(1);
    });

    it('para todos: o número é o lido agora, e sem o material a janela pede ele antes', async () => {
      const pediu = id =>
        esperando({ id, author: `p_${id}`, can_send_all: true });
      const com = (ids, message = 'Oi! Aqui está o e-book.') => ({
        data: painel({
          care: 'on',
          care_id: 9,
          modes: ['comment', 'private'],
          para_quem: 'Quem pedir',
          message,
          to_see: ids.map(pediu),
        }),
      });
      const dela = 'Oi! O curso abre em março.';
      ComentariosIaAPI.saveCuidado.mockResolvedValue(com(['1', '2'], dela));
      ComentariosIaAPI.getCuidado
        .mockResolvedValueOnce(com(['1', '2', '3']))
        .mockResolvedValue(com(['1', '2']));
      ComentariosIaAPI.mandarATodos.mockResolvedValue({ data: { queued: 2 } });
      const wrapper = await montar();
      expect(topo(wrapper)).toContain(
        '3 pessoas ainda não receberam a mensagem'
      );
      expect(topo(wrapper)).toContain('@p_1, @p_2 e mais 1 pessoa');

      await wrapper.find('[data-ia-botao]').trigger('click');
      await flushPromises();
      expect(janela(wrapper).attributes('data-ia-mandar')).toBe('falta');
      expect(janela(wrapper).text()).toContain(
        'Sem o arquivo ou o link, você escreve o que as 2 pessoas vão receber.'
      );

      await wrapper.find('[data-ia-mandar-sem-ele]').trigger('click');
      expect(ComentariosIaAPI.mandarATodos).not.toHaveBeenCalled();
      const confirmar = wrapper.find('[data-ia-mandar-confirmar]');
      expect(confirmar.text()).toBe('Mandar para as 2');
      await wrapper.find('[data-ia-mandar-campo]').setValue(dela);
      ComentariosIaAPI.getCuidado.mockResolvedValue(com(['1', '2'], dela));
      await confirmar.trigger('click');
      await flushPromises();
      // A mensagem do cuidado prometia o material: a dela fica no lugar, antes de ir.
      expect(ComentariosIaAPI.saveCuidado.mock.lastCall[1]).toMatchObject({
        message: dela,
        paraQuem: 'Quem pedir',
        status: 'on',
      });
      expect(ComentariosIaAPI.mandarATodos).toHaveBeenCalledTimes(1);
      expect(janela(wrapper).exists()).toBe(false);

      // A mensagem já é a dela: da próxima vez, a janela não pede o material de novo.
      const depois = await montar();
      await depois.find('[data-ia-botao]').trigger('click');
      await flushPromises();
      expect(janela(depois).attributes('data-ia-mandar')).toBe('mensagem');
      expect(janela(depois).text()).toContain(dela);
    });

    it('sem o material, a mensagem que não pôde ser guardada não sai', async () => {
      ligado([esperando()], {
        modes: ['comment', 'private'],
        message: 'Oi! Aqui está o e-book.',
        button: null,
      });
      ComentariosIaAPI.saveCuidado.mockRejectedValue(new Error('x'));
      const wrapper = await montar();
      await wrapper.find('[data-ia-botao]').trigger('click');
      await wrapper.find('[data-ia-mandar-sem-ele]').trigger('click');
      await wrapper.find('[data-ia-mandar-campo]').setValue('Oi! Me chama?');
      await wrapper.find('[data-ia-mandar-confirmar]').trigger('click');
      await flushPromises();

      expect(ComentariosIaAPI.mandarPrivado).not.toHaveBeenCalled();
      expect(wrapper.find('[data-ia-mandar-erro]').exists()).toBe(true);
      expect(wrapper.find('[data-ia-mandar-campo]').element.value).toBe(
        'Oi! Me chama?'
      );

      // Fechou e voltou: o que ela escreveu continua lá.
      await wrapper.find('[data-ia-janela-fechar]').trigger('click');
      await wrapper.find('[data-ia-botao]').trigger('click');
      await wrapper.find('[data-ia-mandar-sem-ele]').trigger('click');
      expect(wrapper.find('[data-ia-mandar-campo]').element.value).toBe(
        'Oi! Me chama?'
      );
    });

    it('sem o material: o envio falhou e ela mudou o texto; reabrir mostra e manda o novo, não o guardado', async () => {
      const com = message =>
        painel({
          care: 'on',
          care_id: 9,
          modes: ['comment', 'private'],
          message,
          to_see: [esperando()],
        });
      ComentariosIaAPI.getCuidado.mockResolvedValue({
        data: com('Oi! Aqui está o e-book.'),
      });
      ComentariosIaAPI.saveCuidado.mockImplementation((_, { message }) => {
        ComentariosIaAPI.getCuidado.mockResolvedValue({ data: com(message) });
        return Promise.resolve({ data: com(message) });
      });
      recusa(500, 'x');
      const wrapper = await montar();
      const campo = () => wrapper.find('[data-ia-mandar-campo]');
      const mandar = async () => {
        await wrapper.find('[data-ia-mandar-confirmar]').trigger('click');
        await flushPromises();
      };
      await wrapper.find('[data-ia-botao]').trigger('click');
      await wrapper.find('[data-ia-mandar-sem-ele]').trigger('click');
      await campo().setValue('Oi! Versão antiga.');
      await mandar();
      expect(wrapper.find('[data-ia-mandar-erro]').exists()).toBe(true);
      await campo().setValue('Oi! Versão nova.');
      await wrapper.find('[data-ia-janela-fechar]').trigger('click');

      await wrapper.find('[data-ia-botao]').trigger('click');
      expect(campo().element.value).toBe('Oi! Versão nova.');
      aceito();
      await mandar();
      expect(ComentariosIaAPI.saveCuidado.mock.lastCall[1].message).toBe(
        'Oi! Versão nova.'
      );
      expect(ComentariosIaAPI.mandarPrivado).toHaveBeenCalledTimes(2);
      expect(janela(wrapper).exists()).toBe(false);
    });

    it.each([
      ['uma pessoa', ['1'], 'mandarPrivado'],
      ['todos', ['1', '2'], 'mandarATodos'],
    ])(
      '%s: outra pessoa trocou a mensagem com a janela fechada; reabrir mostra a dela, e o texto antigo não passa por cima',
      async (_, ids, enviar) => {
        const com = message => ({
          data: painel({
            care: 'on',
            care_id: 9,
            modes: ['comment', 'private'],
            message,
            to_see: ids.map(id =>
              esperando({ id, author: `p_${id}`, can_send_all: true })
            ),
          }),
        });
        ComentariosIaAPI.getCuidado.mockResolvedValue(com('Oi! E-book aqui.'));
        ComentariosIaAPI.saveCuidado.mockImplementation((alvo, { message }) => {
          ComentariosIaAPI.getCuidado.mockResolvedValue(com(message));
          return Promise.resolve(com(message));
        });
        ComentariosIaAPI[enviar].mockRejectedValue(new Error('x'));
        const wrapper = await montar();
        const campo = () => wrapper.find('[data-ia-mandar-campo]');
        await wrapper.find('[data-ia-botao]').trigger('click');
        await flushPromises();
        await wrapper.find('[data-ia-mandar-sem-ele]').trigger('click');
        await campo().setValue('Oi! Versão antiga.');
        await wrapper.find('[data-ia-mandar-confirmar]').trigger('click');
        await flushPromises();
        expect(wrapper.find('[data-ia-mandar-erro]').exists()).toBe(true);
        await campo().setValue('Oi! Versão nova.');
        await wrapper.find('[data-ia-janela-fechar]').trigger('click');

        const daOutra = 'Oi! Pegue aqui: https://loja.com/e';
        let chegou;
        ComentariosIaAPI.getCuidado.mockReturnValue(
          new Promise(resolve => {
            chegou = resolve;
          })
        );
        await wrapper.find('[data-ia-botao]').trigger('click');
        expect(campo().element.value).toBe('Oi! Versão nova.');
        chegou(com(daOutra));
        await flushPromises();
        expect(campo().exists()).toBe(false);
        expect(janela(wrapper).text()).toContain(daOutra);

        ComentariosIaAPI.saveCuidado.mockClear();
        ComentariosIaAPI[enviar].mockResolvedValue({ data: { queued: 2 } });
        await wrapper.find('[data-ia-mandar-confirmar]').trigger('click');
        await flushPromises();
        expect(ComentariosIaAPI.saveCuidado).not.toHaveBeenCalled();
        expect(ComentariosIaAPI[enviar]).toHaveBeenCalledTimes(2);
      }
    );

    it('"Colocar o material" abre a mensagem, e guardar volta para a janela de mandar', async () => {
      ligado([esperando()], {
        modes: ['comment', 'private'],
        message: 'Oi!',
        button: null,
        para_quem: 'Todos',
      });
      ComentariosIaAPI.previa.mockResolvedValue({ data: null });
      ComentariosIaAPI.saveCuidado.mockResolvedValue({
        data: painel({
          care: 'on',
          modes: ['comment', 'private'],
          message: 'Oi! https://loja.com/e',
          to_see: [esperando()],
        }),
      });
      const wrapper = await montar();
      await wrapper.find('[data-ia-botao]').trigger('click');
      await wrapper.find('[data-ia-mandar-colocar]').trigger('click');
      await flushPromises();
      expect(janela(wrapper).exists()).toBe(false);
      expect(wrapper.find('[data-ia-dono-message]').exists()).toBe(true);

      await wrapper.find('[data-ia-dono-next]').trigger('click');
      await flushPromises();
      await wrapper.find('[data-ia-dono-start]').trigger('click');
      await flushPromises();
      expect(janela(wrapper).attributes('data-ia-mandar')).toBe('mensagem');
      expect(ComentariosIaAPI.mandarPrivado).not.toHaveBeenCalled();
    });

    describe('o envio para todos terminou', () => {
      const naoFoi = id =>
        esperando({ id, author: `p_${id}`, kind: 'failed', can_retry: true });
      const terminou = (queue, to_see = [], extra = {}) =>
        ligado(to_see, {
          modes: ['comment', 'private'],
          queue: { waiting: 0, retrying: [], hours: 0, missed: 0, ...queue },
          ...extra,
        });

      it.each([
        ['direct', 38, 'Pronto. 38 pessoas receberam.'],
        ['direct', 1, 'Pronto. 1 pessoa recebeu.'],
        [SO_SEGUIDOR, 38, 'Pronto. O convite chegou para 38 pessoas.'],
        [SO_SEGUIDOR, 1, 'Pronto. O convite chegou para 1 pessoa.'],
      ])('%s, %s receberam: "%s"', async (delivery, retried, frase) => {
        terminou({ retried }, [], { delivery });
        expect(recado(await montar())).toBe(frase);
      });

      it('só uma parte recebeu: a boa notícia no alto, e quem faltou na fila, com "Mandar de novo"', async () => {
        terminou({ retried: 10, missed: 2 }, [naoFoi('1'), naoFoi('2')]);
        const wrapper = await montar();
        expect(recado(wrapper)).toBe('Pronto. 10 pessoas receberam.');
        expect(topo(wrapper)).toContain('2 pessoas não receberam a mensagem');
        expect(wrapper.find('[data-ia-botao]').text()).toBe('Mandar de novo');
      });

      it.each([
        ['ninguém recebeu', { retried: 0, missed: 2 }, {}],
        ['ainda está mandando', { retried: 5, retrying: ['3'] }, {}],
        ['não deu para ler', { retried: 36 }, { status: 'needs_login' }],
      ])('%s: não diz "Pronto"', async (_, queue, extra) => {
        terminou(queue, [naoFoi('1'), naoFoi('2')], extra);
        const wrapper = await montar();
        expect(wrapper.find('[data-ia-recado]').exists()).toBe(false);
        expect(wrapper.text()).not.toContain('Pronto.');
      });
    });

    it('para todos: o envio falha; a janela fica com o erro, e o mesmo botão manda de novo', async () => {
      const pediu = id =>
        esperando({ id, author: `p_${id}`, can_send_all: true });
      ligado([pediu('1'), pediu('2')], { modes: ['comment', 'private'] });
      ComentariosIaAPI.mandarATodos.mockRejectedValueOnce(new Error('x'));
      const wrapper = await montar();
      const confirmar = () => wrapper.find('[data-ia-mandar-confirmar]');
      await wrapper.find('[data-ia-botao]').trigger('click');
      await flushPromises();
      await confirmar().trigger('click');
      await flushPromises();
      expect(wrapper.find('[data-ia-mandar-erro]').text()).toBe(
        'Não saiu. Toque em Mandar de novo. Ninguém recebe duas vezes.'
      );
      expect(confirmar().text()).toBe('Mandar de novo');

      ComentariosIaAPI.mandarATodos.mockResolvedValue({ data: { queued: 2 } });
      await confirmar().trigger('click');
      await flushPromises();
      expect(ComentariosIaAPI.mandarATodos).toHaveBeenCalledTimes(2);
      expect(janela(wrapper).exists()).toBe(false);
    });

    it('"Mandar de novo" para todos sai no toque; se falhar, a linha do alto diz', async () => {
      const falhou = id =>
        esperando({ id, author: `p_${id}`, kind: 'failed', can_retry: true });
      ligado([falhou('1'), falhou('2')]);
      ComentariosIaAPI.mandarDeNovo.mockRejectedValue(new Error('x'));
      const wrapper = await montar();
      expect(topo(wrapper)).toContain('2 pessoas não receberam a mensagem');

      const botao = wrapper.find('[data-ia-botao]');
      expect(botao.text()).toBe('Mandar de novo');
      await botao.trigger('click');
      await flushPromises();
      expect(ComentariosIaAPI.mandarDeNovo).toHaveBeenCalledTimes(1);
      expect(recado(wrapper)).toBe(
        'Não saiu. Toque em Mandar de novo. Ninguém recebe duas vezes.'
      );
    });

    it.each([
      ['"Mandar de novo"', { kind: 'failed', can_retry: true }, 'mandarDeNovo'],
      ['"Mandar para todos"', { can_send_all: true }, 'mandarATodos'],
    ])(
      '%s aceito, e a leitura falha: a tela diz que está mandando, sem repetir que não receberam',
      async (_, extra, pedido) => {
        ligado(
          ['1', '2'].map(id => esperando({ id, author: `p_${id}`, ...extra })),
          { modes: ['comment', 'private'] }
        );
        ComentariosIaAPI[pedido].mockResolvedValue({ data: { queued: 2 } });
        const wrapper = await montar();
        const abre = wrapper.find('[data-ia-botao]');
        if (pedido === 'mandarATodos') {
          await abre.trigger('click');
          await flushPromises();
        }
        ComentariosIaAPI.getCuidado.mockRejectedValue(new Error('x'));
        await (
          pedido === 'mandarATodos'
            ? wrapper.find('[data-ia-mandar-confirmar]')
            : abre
        ).trigger('click');
        await flushPromises();

        expect(topo(wrapper)).toContain('mandando para 2 pessoas');
        expect(topo(wrapper)).toContain('Pode sair desta tela.');
        expect(topo(wrapper)).not.toContain('não receberam');
        expect(wrapper.find('[data-ia-botao]').exists()).toBe(false);
      }
    );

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

      it('o privado recusado no post: o alto diz que caiu e reconecta a mesma caixa', async () => {
        instagramClient.generateAuthorization.mockResolvedValue(LOGIN);
        ligado([esperando()]);
        recusa(422, 'needs_login');
        const wrapper = await montar({ instagramInboxId: 7 });

        await chamar(wrapper);
        expect(janela(wrapper).exists()).toBe(false);
        expect(aviso(wrapper).attributes('data-ia-aviso-ig')).toBe(
          'desconectou'
        );
        expect(aviso(wrapper).text()).toContain(AVISO.DESCONECTOU.TITULO);
        expect(wrapper.find('[data-ia-aviso-ig-texto]').text()).toBe(
          'Entre de novo com @corretora. Leva um minuto, e Ana volta a responder.'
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

      it('Painel sem a lista: o alto é o do Instagram, com um botão só, e a tela não diz que está tudo em dia', async () => {
        semLista('needs_login', {
          inbox_id: 7,
          modes: ['private'],
          queue: { waiting: 5, retrying: [], hours: 1 },
        });
        const wrapper = await montar(doAnuncio);

        expect(aviso(wrapper).attributes('data-ia-aviso-ig')).toBe(
          'desconectou'
        );
        expect(wrapper.find('[data-ia-aviso-ig-texto]').text()).toBe(
          'Faltam 5 pessoas. Entre de novo, e Ana continua de onde parou.'
        );
        expect(wrapper.find('[data-ia-painel-problem]').exists()).toBe(false);
        expect(wrapper.findAll('[data-heroi]')).toHaveLength(1);
        expect(wrapper.text()).not.toContain('Ninguém precisa de você');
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
          'Copiar o link'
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

          expect(problema(wrapper).text()).toContain('O Facebook desconectou');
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
          expect(wrapper.find('[data-ia-primeira]').exists()).toBe(true);
          expect(recado(wrapper)).toBe(
            'Pronto. O Facebook voltou, e Ana já está cuidando dos comentários.'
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
          expect(problema(wrapper).text()).toContain('O Facebook desconectou');

          ligado([esperando({ network: 'facebook' })], { network: 'facebook' });
          await conectarOFacebook(wrapper);

          expect(problema(wrapper).exists()).toBe(false);
          expect(recado(wrapper)).toContain('O Facebook voltou');
        });

        it('entrou com outro Facebook, ou deixou a Página desmarcada: diz isso, sem o recado de erro, e pede de novo', async () => {
          semLista('needs_login', { network: 'facebook' });
          FBChannel.reauthorizeFacebookPage.mockRejectedValue({
            response: { status: 422 },
          });
          const wrapper = await montar(daPagina);

          await conectarOFacebook(wrapper);
          expect(problema(wrapper).text()).toContain(
            'Esta Página não está nesse Facebook'
          );
          expect(useAlert).not.toHaveBeenCalled();
          await conectarOFacebook(wrapper);

          expect(facebook.login.mock.calls[1][1]).toEqual({ askAgain: true });
        });

        it('entrou e ainda falta permissão: diz, e o próximo toque pede de novo o que foi recusado', async () => {
          semLista('needs_permission', { network: 'facebook' });
          const wrapper = await montar(daPagina);

          await conectarOFacebook(wrapper);
          expect(problema(wrapper).text()).toContain(
            'Entre outra vez e aceite tudo.'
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
          expect(problema(wrapper).text()).toContain('O Facebook desconectou');
          expect(wrapper.find('[data-ia-painel-connect]').exists()).toBe(true);
        });

        it('sem poder trocar a credencial da caixa: diz a quem pedir, sem o botão', async () => {
          chaves.faltam = ['integration_manage'];
          semLista('needs_login', { network: 'facebook' });
          const wrapper = await montar(daPagina);

          expect(wrapper.find('[data-ia-painel-connect]').exists()).toBe(false);
          expect(problema(wrapper).text()).toContain(
            'Mande o link desta tela para quem cuida da conta entrar de novo.'
          );
        });

        it('no anúncio, quem lê é a conexão dos Anúncios da Meta: o botão leva a ela', async () => {
          semLista('needs_login', { network: 'facebook' });
          const wrapper = await montar(doAnuncio);

          const conectar = wrapper.find('[data-ia-painel-connect]');
          expect(conectar.text()).toBe('Conectar os Anúncios');
          expect(problema(wrapper).text()).toContain(
            'Os Anúncios da Meta desconectaram'
          );
          await conectar.trigger('click');
          expect(push).toHaveBeenCalledWith(
            expect.objectContaining({ name: 'campaigns_meta_ads_index' })
          );
        });

        it('o privado recusado pelo login: depois de conectar, a pessoa volta para a fila', async () => {
          ligado([esperando({ network: 'facebook' })], { network: 'facebook' });
          recusa(422, 'needs_login');
          const wrapper = await montar(daPagina);
          await chamar(wrapper);
          expect(wrapper.find('[data-ia-primeira]').exists()).toBe(false);

          await wrapper.find('[data-ia-painel-connect]').trigger('click');
          await flushPromises();

          expect(FBChannel.reauthorizeFacebookPage).toHaveBeenCalled();
          expect(problema(wrapper).exists()).toBe(false);
          expect(wrapper.find('[data-ia-botao]').text()).toBe(
            'Mandar no privado'
          );
        });
      });

      it('volta do login que deu certo: "Pronto", e o aviso sai do endereço', async () => {
        rota.query = { perfil: 'instagram-7', conexao: 'ok' };
        ligado([esperando()]);
        const wrapper = await montar({ instagramInboxId: 7 });

        expect(aviso(wrapper).exists()).toBe(false);
        expect(recado(wrapper)).toBe(
          'Pronto. O Instagram voltou, e Ana já está cuidando dos comentários.'
        );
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
        expect(aviso(wrapper).text()).toContain('Falta liberar o @corretora');
        expect(window.localStorage.getItem(MARCA)).not.toBeNull();

        const pedido = wrapper.find('[data-ia-pedido-passo]');
        expect(pedido.text()).toBe('Pedir por e-mail');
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
          'Entre de novo com @corretora. Se abrir outro perfil, troque antes de continuar.'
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
          'Falta liberar o seu Instagram'
        );
        await wrapper.find('[data-ia-pedido-passo]').trigger('click');
        expect(decodeURIComponent(abrir.mock.calls[0][0])).toContain(
          'Instagram: (caixa 7)'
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
          'Liberar os comentários do Instagram @corretora. Conta: Corretora Exemplo (24). Quem pede: Ana.'
        );
        // Sem canal de verdade, nada de "Ver a ajuda": a frase pronta é a ação.
        expect(wrapper.find('[data-ia-pedido-passo]').text()).toBe(
          'Copiar o pedido'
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
          expect(wrapper.find('[data-ia-aviso-ig-texto]').text()).toBe(
            'O Instagram não respondeu. Tento de novo sozinho em 1 minuto; se preferir, toque em “Entrar no Instagram”.'
          );

          // A do minuto, sem toque: falhou de novo, e a pessoa decide quando.
          await vi.advanceTimersByTimeAsync(60000 + 3000);
          await flushPromises();
          expect(instagramClient.generateAuthorization).toHaveBeenCalledTimes(
            4
          );
          expect(wrapper.find('[data-ia-aviso-ig-texto]').text()).toBe(
            'O Instagram continua sem responder. Toque em “Entrar no Instagram” daqui a pouco.'
          );

          await wrapper.find('[data-ia-aviso-ig-entrar]').trigger('click');
          await flushPromises();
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

    it('quem não pode refazer a conexão dos Anúncios manda o link a quem pode', async () => {
      chaves.faltam = ['meta_ads_manage'];
      ligado([esperando()]);
      recusa(422, 'not_connected');
      const wrapper = await montar();

      await chamar(wrapper);

      const aviso = wrapper.find('[data-ia-painel-problem]');
      expect(aviso.text()).toContain('Mande o link desta tela');
      expect(wrapper.find('[data-ia-painel-connect]').exists()).toBe(false);
      expect(wrapper.find('[data-ia-copiar-link]').text()).toBe(
        'Copiar o link'
      );
    });
  });

  // #4059: a resposta sem sair de Cuidar dos comentários, no post e no anúncio.
  describe('responder aqui mesmo (#4059)', () => {
    const pergunta = (extra = {}) => ({
      id: 'c-9',
      network: 'instagram',
      author: 'mari',
      text: 'Tem no P?',
      kind: 'no_private',
      ...extra,
    });
    const naFila = (to_see, extra = {}) =>
      ComentariosIaAPI.getCuidado.mockResolvedValue({
        data: painel({ care: 'on', modes: ['comment'], to_see, ...extra }),
      });
    const falha = (status, codigo) =>
      Object.assign(new Error('x'), {
        response: status && { status, data: { error: codigo } },
      });
    const janela = wrapper => wrapper.find('[data-ia-responder]');
    const enviar = wrapper => wrapper.find('[data-ia-responder-enviar]');
    const abrir = async (wrapper, texto) => {
      await wrapper.find('[data-ia-botao]').trigger('click');
      if (texto)
        await wrapper.find('[data-ia-responder-campo]').setValue(texto);
    };
    const mandar = async wrapper => {
      await enviar(wrapper).trigger('click');
      await flushPromises();
    };

    it('abre com o comentário, a caixa e um botão; enviou, a pessoa sai da fila na hora', async () => {
      naFila([pergunta()]);
      SeusPostsAPI.reply.mockResolvedValue({});
      const wrapper = await montar();
      expect(topo(wrapper)).toContain('Uma pergunta sem resposta');
      expect(wrapper.find('[data-ia-botao]').text()).toBe('Responder');

      await abrir(wrapper);
      expect(janela(wrapper).text()).toContain('“Tem no P?”');
      expect(enviar(wrapper).text()).toBe('Enviar');
      await enviar(wrapper).trigger('click');
      expect(wrapper.find('[data-ia-responder-dica]').text()).toBe(
        'Escreva a sua resposta primeiro.'
      );
      expect(SeusPostsAPI.reply).not.toHaveBeenCalled();

      await wrapper.find('[data-ia-responder-campo]').setValue(' Tem sim! ');
      await mandar(wrapper);
      expect(SeusPostsAPI.reply).toHaveBeenCalledWith({
        perfil: 'instagram-7',
        postId: '1790',
        commentId: 'c-9',
        content: 'Tem sim!',
      });
      expect(janela(wrapper).exists()).toBe(false);
      expect(recado(wrapper)).toBe('Enviado. @mari já pode ver no post.');
      // A lista lida de novo ainda traz o comentário: ele não volta para a tela.
      expect(wrapper.find('[data-ia-primeira]').exists()).toBe(false);
    });

    it('não saiu: a janela fica com o texto, e o botão vira "Enviar de novo"', async () => {
      naFila([pergunta()]);
      SeusPostsAPI.reply.mockRejectedValue(falha(422, 'meta_refused'));
      const wrapper = await montar();
      await abrir(wrapper, 'Tem sim!');
      await mandar(wrapper);

      expect(wrapper.find('[data-ia-responder-aviso]').text()).toBe(
        'Não saiu. Toque em Enviar de novo.'
      );
      expect(enviar(wrapper).text()).toBe('Enviar de novo');
      expect(wrapper.find('[data-ia-responder-campo]').element.value).toBe(
        'Tem sim!'
      );
    });

    it.each([
      [
        'ela saiu da lista: não espera mais',
        [],
        'Tudo certo. @mari não precisa mais de resposta.',
      ],
      ['ela continua lá: não saiu', [pergunta()], null],
    ])(
      'sem resposta da rede, a lista lida agora decide · %s',
      async (_, depois, texto) => {
        naFila([pergunta()]);
        SeusPostsAPI.reply.mockRejectedValue(falha());
        const wrapper = await montar();
        await abrir(wrapper, 'Tem sim!');
        naFila(depois);
        vi.useFakeTimers();
        await enviar(wrapper).trigger('click');
        await vi.advanceTimersByTimeAsync(1000);
        // Continua na lista: o envio pode estar terminando, e a tela lê mais uma vez antes de oferecer outro.
        if (!texto) expect(enviar(wrapper).text()).toBe('Enviando…');
        await vi.advanceTimersByTimeAsync(9000);
        vi.useRealTimers();

        if (!texto) expect(enviar(wrapper).text()).toBe('Enviar de novo');
        expect(janela(wrapper).exists()).toBe(!texto);
        expect(wrapper.find('[data-ia-recado]').exists()).toBe(Boolean(texto));
        if (texto) expect(recado(wrapper)).toBe(texto);
      }
    );

    it('sem a rede também na releitura: a tela não diz que não saiu, e o botão confere sem mandar de novo', async () => {
      naFila([pergunta()]);
      SeusPostsAPI.reply.mockRejectedValue(falha());
      const wrapper = await montar();
      await abrir(wrapper, 'Tem sim!');
      ComentariosIaAPI.getCuidado.mockRejectedValue(falha());
      await mandar(wrapper);
      expect(wrapper.find('[data-ia-responder-aviso]').text()).toBe(
        'A sua resposta pode ter saído. Toque em Conferir.'
      );

      // Fechar e abrir não apaga a dúvida.
      await wrapper.find('[data-ia-janela-fechar]').trigger('click');
      await abrir(wrapper);
      expect(enviar(wrapper).text()).toBe('Conferir');

      await mandar(wrapper);
      expect(wrapper.find('[data-ia-responder-aviso]').text()).toBe(
        'O Instagram ainda não respondeu. Tente de novo daqui a pouco.'
      );

      // A internet voltou: a tela confere sozinha.
      naFila([]);
      window.dispatchEvent(new Event('online'));
      await flushPromises();
      expect(SeusPostsAPI.reply).toHaveBeenCalledTimes(1);
      expect(janela(wrapper).exists()).toBe(false);
      expect(recado(wrapper)).toBe(
        'Tudo certo. @mari não precisa mais de resposta.'
      );
    });

    it('a lista não chega mais até o comentário: a tela pergunta ao servidor pela mesma resposta, sem deixar ninguém na dúvida', async () => {
      const antigo = pergunta({ created_time: '2026-12-20T10:00:00Z' });
      naFila([antigo]);
      SeusPostsAPI.reply.mockRejectedValueOnce(falha());
      const wrapper = await montar();
      await abrir(wrapper, 'Tem sim!');
      SeusPostsAPI.reply.mockResolvedValue({});
      naFila([], {
        unread_recent: 'limit',
        read_until: '2026-12-20T12:00:00Z',
      });
      await mandar(wrapper);

      expect(SeusPostsAPI.reply).toHaveBeenCalledTimes(2);
      expect(SeusPostsAPI.reply.mock.calls[1]).toEqual(
        SeusPostsAPI.reply.mock.calls[0]
      );
      expect(janela(wrapper).exists()).toBe(false);
      expect(recado(wrapper)).toBe('Enviado. @mari já pode ver no post.');
    });

    it('a pessoa apagou o comentário: a linha do alto diz, e a fila anda', async () => {
      naFila([pergunta()]);
      SeusPostsAPI.reply.mockRejectedValue(falha(404, 'comment_not_found'));
      const wrapper = await montar();
      await abrir(wrapper, 'Tem sim!');
      await mandar(wrapper);

      expect(recado(wrapper)).toBe(
        '@mari apagou o comentário. Não precisa mais responder.'
      );
      expect(janela(wrapper).exists()).toBe(false);
    });

    it('fechou sem enviar: o texto continua lá quando abre de novo', async () => {
      naFila([pergunta()]);
      const wrapper = await montar();
      await abrir(wrapper, 'Tem s');
      await wrapper.find('[data-ia-janela-fechar]').trigger('click');
      expect(janela(wrapper).exists()).toBe(false);

      await abrir(wrapper);
      expect(wrapper.find('[data-ia-responder-campo]').element.value).toBe(
        'Tem s'
      );
    });

    it('a resposta fica pendurada, sem voltar nem falhar: passado o prazo, a tela confere e deixa mandar', async () => {
      naFila([pergunta()]);
      SeusPostsAPI.reply.mockReturnValue(new Promise(() => {}));
      const wrapper = await montar();
      await abrir(wrapper, 'Tem sim!');
      vi.useFakeTimers();
      await enviar(wrapper).trigger('click');
      expect(enviar(wrapper).text()).toBe('Enviando…');
      await vi.advanceTimersByTimeAsync(60000);
      vi.useRealTimers();
      await flushPromises();

      expect(enviar(wrapper).text()).toBe('Enviar de novo');
      expect(SeusPostsAPI.reply).toHaveBeenCalledTimes(1);
    });

    it('fechou no meio do envio: reabrir não manda duas vezes, e a falha aparece no alto', async () => {
      naFila([pergunta()]);
      let recusar;
      SeusPostsAPI.reply.mockReturnValue(
        new Promise((_, reject) => {
          recusar = reject;
        })
      );
      const wrapper = await montar();
      await abrir(wrapper, 'Tem sim!');
      await enviar(wrapper).trigger('click');
      await wrapper.find('[data-ia-janela-fechar]').trigger('click');
      await abrir(wrapper);
      expect(enviar(wrapper).text()).toBe('Enviando…');
      await enviar(wrapper).trigger('click');
      expect(SeusPostsAPI.reply).toHaveBeenCalledTimes(1);

      await wrapper.find('[data-ia-janela-fechar]').trigger('click');
      recusar(falha(422, 'meta_refused'));
      await flushPromises();
      expect(recado(wrapper)).toContain('A resposta para @mari não saiu.');
    });

    it('a conexão caiu: entra no Instagram, e a volta do login manda a resposta uma vez só', async () => {
      const assign = vi.fn();
      vi.stubGlobal('location', { assign, href: 'https://painel/cuidar' });
      try {
        naFila([pergunta()]);
        instagramClient.generateAuthorization.mockResolvedValue({
          data: { url: 'https://instagram.example/login' },
        });
        SeusPostsAPI.reply.mockRejectedValueOnce(falha(422, 'needs_login'));
        const wrapper = await montar({ instagramInboxId: 7 });
        await abrir(wrapper, 'Tem sim!');
        await mandar(wrapper);
        expect(wrapper.find('[data-ia-responder-aviso]').text()).toBe(
          'O Instagram desconectou. Entre de novo, e a sua resposta vai junto.'
        );
        expect(enviar(wrapper).text()).toBe('Entrar e enviar');
        await mandar(wrapper);
        expect(assign).toHaveBeenCalledWith('https://instagram.example/login');
        wrapper.unmount();
        montadas.pop();

        SeusPostsAPI.reply.mockClear();
        SeusPostsAPI.reply.mockResolvedValue({});
        rota.query = { conexao: 'ok' };
        const volta = await montar({ instagramInboxId: 7 });
        expect(SeusPostsAPI.reply).toHaveBeenCalledTimes(1);
        expect(SeusPostsAPI.reply.mock.lastCall[0].content).toBe('Tem sim!');
        expect(recado(volta)).toBe('Enviado. @mari já pode ver no post.');

        await montar({ instagramInboxId: 7 });
        expect(SeusPostsAPI.reply).toHaveBeenCalledTimes(1);
      } finally {
        vi.unstubAllGlobals();
      }
    });

    it('foi ao login e voltou sem entrar: uma entrada de depois não manda a resposta antiga', async () => {
      vi.stubGlobal('location', { assign: vi.fn(), href: 'https://painel' });
      try {
        naFila([pergunta()]);
        instagramClient.generateAuthorization.mockResolvedValue({
          data: { url: 'https://instagram.example/login' },
        });
        SeusPostsAPI.reply.mockRejectedValue(falha(422, 'needs_login'));
        const wrapper = await montar({ instagramInboxId: 7 });
        await abrir(wrapper, 'Tem sim!');
        await mandar(wrapper);
        await mandar(wrapper);
        wrapper.unmount();
        montadas.pop();
        SeusPostsAPI.reply.mockClear();

        // O "voltar" do navegador, e só depois a entrada pelo alto da tela.
        (await montar({ instagramInboxId: 7 })).unmount();
        montadas.pop();
        rota.query = { conexao: 'ok' };
        const volta = await montar({ instagramInboxId: 7 });
        expect(SeusPostsAPI.reply).not.toHaveBeenCalled();
        await abrir(volta);
        expect(volta.find('[data-ia-responder-campo]').element.value).toBe(
          'Tem sim!'
        );
      } finally {
        vi.unstubAllGlobals();
      }
    });

    it('o login não abriu: a janela diz, e a tela não vai ao Instagram sozinha depois', async () => {
      const assign = vi.fn();
      vi.stubGlobal('location', { assign, href: 'https://painel' });
      vi.useFakeTimers();
      try {
        naFila([pergunta()]);
        instagramClient.generateAuthorization.mockRejectedValue(falha(503));
        SeusPostsAPI.reply.mockRejectedValue(falha(422, 'needs_login'));
        const wrapper = await montar({ instagramInboxId: 7 });
        await abrir(wrapper, 'Tem sim!');
        await mandar(wrapper);
        await enviar(wrapper).trigger('click');
        await vi.advanceTimersByTimeAsync(3000);
        expect(wrapper.find('[data-ia-responder-aviso]').text()).toBe(
          'Ainda não entrou. Toque em Entrar e enviar de novo.'
        );
        instagramClient.generateAuthorization.mockClear();
        instagramClient.generateAuthorization.mockResolvedValue({
          data: { url: 'https://instagram.example/login' },
        });
        await vi.advanceTimersByTimeAsync(61000);
        expect(instagramClient.generateAuthorization).not.toHaveBeenCalled();
        expect(assign).not.toHaveBeenCalled();
      } finally {
        vi.useRealTimers();
        vi.unstubAllGlobals();
      }
    });

    it('fechou a janela depois de tentar entrar: a volta do login não manda sozinha', async () => {
      naFila([pergunta({ network: 'facebook' })], { network: 'facebook' });
      SeusPostsAPI.reply.mockRejectedValue(falha(422, 'needs_login'));
      facebook.login.mockResolvedValue(null);
      const wrapper = await montar({ facebookInboxId: 9 });
      await abrir(wrapper, 'Tem sim!');
      await mandar(wrapper);
      await mandar(wrapper);
      expect(wrapper.find('[data-ia-responder-aviso]').text()).toBe(
        'Ainda não entrou. Toque em Entrar e enviar de novo.'
      );
      await wrapper.find('[data-ia-janela-fechar]').trigger('click');

      SeusPostsAPI.reply.mockClear();
      rota.query = { conexao: 'ok' };
      await montar({ facebookInboxId: 9 });
      expect(SeusPostsAPI.reply).not.toHaveBeenCalled();
    });

    it('no Facebook, entra aqui mesmo e a resposta sai em seguida', async () => {
      naFila([pergunta({ network: 'facebook' })], { network: 'facebook' });
      SeusPostsAPI.reply
        .mockRejectedValueOnce(falha(422, 'needs_login'))
        .mockResolvedValue({});
      const wrapper = await montar({ facebookInboxId: 9 });
      await abrir(wrapper, 'Tem sim!');
      await mandar(wrapper);
      await mandar(wrapper);

      expect(FBChannel.reauthorizeFacebookPage).toHaveBeenCalled();
      expect(SeusPostsAPI.reply).toHaveBeenCalledTimes(2);
      expect(janela(wrapper).exists()).toBe(false);
    });

    it('no Facebook, entrou e o comentário já não espera: a janela fecha e o alto diz', async () => {
      naFila([pergunta({ network: 'facebook' })], { network: 'facebook' });
      SeusPostsAPI.reply.mockRejectedValue(falha(422, 'needs_login'));
      const wrapper = await montar({ facebookInboxId: 9 });
      await abrir(wrapper, 'Tem sim!');
      await mandar(wrapper);
      naFila([], { network: 'facebook' });
      await mandar(wrapper);

      expect(SeusPostsAPI.reply).toHaveBeenCalledTimes(1);
      expect(janela(wrapper).exists()).toBe(false);
      expect(recado(wrapper)).toContain('não precisa mais de resposta.');
    });

    it('entrou, e a rede do comentário não foi lida: não diz que resolveu, e o texto fica', async () => {
      naFila([pergunta({ network: 'facebook' })], { network: 'facebook' });
      SeusPostsAPI.reply.mockRejectedValue(falha(422, 'needs_login'));
      const wrapper = await montar({ facebookInboxId: 9 });
      await abrir(wrapper, 'Tem sim!');
      await mandar(wrapper);
      naFila([], {
        network: 'both',
        network_status: { instagram: 'ready', facebook: 'meta_unavailable' },
      });
      await mandar(wrapper);

      expect(SeusPostsAPI.reply).toHaveBeenCalledTimes(1);
      expect(janela(wrapper).exists()).toBe(true);
      expect(wrapper.find('[data-ia-responder-campo]').element.value).toBe(
        'Tem sim!'
      );
      expect(recado(wrapper)).not.toContain('não precisa mais de resposta.');
    });

    it('quem não pode entrar copia o link, e a resposta fica guardada', async () => {
      chaves.faltam = ['integration_manage'];
      naFila([pergunta()]);
      SeusPostsAPI.reply.mockRejectedValue(falha(422, 'needs_login'));
      const wrapper = await montar({ instagramInboxId: 7 });
      await abrir(wrapper, 'Tem sim!');
      await mandar(wrapper);

      expect(wrapper.find('[data-ia-responder-aviso]').text()).toContain(
        'A sua resposta fica guardada.'
      );
      expect(enviar(wrapper).text()).toBe('Copiar o link');
    });

    it('com o Direct aberto, "Responder" vai para a conversa', async () => {
      naFila([
        pergunta({ direct_open: true, conversation_path: '/app/conversas/4' }),
      ]);
      const wrapper = await montar();
      await abrir(wrapper);

      expect(push).toHaveBeenCalledWith('/app/conversas/4');
      expect(janela(wrapper).exists()).toBe(false);
    });

    it('da resposta para o material no privado, só enquanto não escreveu', async () => {
      naFila([pergunta({ kind: 'complaint', can_send_private: true })], {
        modes: ['comment', 'private'],
        message: 'Oi! https://loja.com/e',
      });
      const wrapper = await montar();
      await abrir(wrapper);
      const link = () => wrapper.find('[data-ia-responder-mandar]');
      await wrapper.find('[data-ia-responder-campo]').setValue('Oi');
      expect(link().exists()).toBe(false);
      await wrapper.find('[data-ia-responder-campo]').setValue('');
      await link().trigger('click');

      expect(janela(wrapper).exists()).toBe(false);
      expect(wrapper.find('[data-ia-mandar]').exists()).toBe(true);
    });

    it('sem a tela dos comentários, abre o post na rede e lê de novo na volta', async () => {
      naFila([pergunta()]);
      const wrapper = await montar({
        redesQueRespondem: [],
        post: { text: 'Promoção', link: 'https://www.instagram.com/p/abc/' },
      });
      const botao = wrapper.find('[data-ia-botao]');
      expect(botao.text()).toBe('Responder no Instagram');
      expect(botao.attributes('href')).toBe('https://www.instagram.com/p/abc/');
      expect(wrapper.find('[data-ia-dica]').text()).toBe(
        'O post abre no Instagram. Procure por @mari nos comentários.'
      );
      botao.element.addEventListener('click', e => e.preventDefault());
      await botao.trigger('click');
      expect(janela(wrapper).exists()).toBe(false);

      naFila([]);
      document.dispatchEvent(new Event('visibilitychange'));
      await flushPromises();
      expect(wrapper.find('[data-ia-primeira]').exists()).toBe(false);
    });
  });

  describe('ajustes (#4059)', () => {
    const abrir = async (extra = {}, props = {}) => {
      ComentariosIaAPI.getCuidado.mockResolvedValue({
        data: painel({ care: 'on', modes: ['comment'], ...extra }),
      });
      const wrapper = await montar(props);
      await wrapper.find('[data-ia-ajustes]').trigger('click');
      return wrapper;
    };

    it('pausar volta para a tela, que oferece "Voltar a cuidar"', async () => {
      ComentariosIaAPI.saveCuidado.mockImplementation((_, { status }) =>
        Promise.resolve({ data: painel({ care: status, modes: ['comment'] }) })
      );
      const wrapper = await abrir();
      expect(topo(wrapper)).toContain('Ajustes deste post');
      await wrapper.find('[data-ia-ajuste="pausar"]').trigger('click');
      await flushPromises();
      expect(topo(wrapper)).toContain('Você pausou as respostas');

      await wrapper.find('[data-ia-botao]').trigger('click');
      await flushPromises();
      expect(ComentariosIaAPI.saveCuidado.mock.lastCall[1].status).toBe('on');
      expect(topo(wrapper)).toContain('Tudo pronto');
    });

    it('o que o agente escondeu volta a aparecer no post', async () => {
      SeusPostsAPI.hide.mockResolvedValue({});
      const wrapper = await abrir({
        hidden: [
          { id: 'h-1', network: 'instagram', author: 'bot', text: 'spam' },
        ],
      });
      await wrapper.find('[data-ia-ajuste="outros"]').trigger('click');
      await wrapper
        .find('[data-ia-outros="escondidos"] button')
        .trigger('click');
      await flushPromises();

      expect(SeusPostsAPI.hide).toHaveBeenCalledWith({
        perfil: 'instagram-7',
        postId: '1790',
        commentId: 'h-1',
        hidden: false,
      });
      expect(recado(wrapper)).toBe(
        'Pronto. O comentário voltou a aparecer no post.'
      );
      expect(wrapper.find('[data-ia-outros]').exists()).toBe(false);
    });

    it('mostrado de novo e ainda sem resposta, ele entra na fila logo depois da releitura', async () => {
      SeusPostsAPI.hide.mockResolvedValue({});
      const item = {
        id: 'h-1',
        network: 'instagram',
        author: 'ana',
        text: 'Quanto custa?',
      };
      const wrapper = await abrir({ hidden: [item] });
      ComentariosIaAPI.getCuidado.mockResolvedValue({
        data: painel({
          care: 'on',
          modes: ['comment'],
          // A leitura atrasada ainda o traz escondido: ele não volta para lá.
          hidden: [item],
          to_see: [{ ...item, kind: 'kept', waiting: true }],
        }),
      });
      await wrapper.find('[data-ia-ajuste="outros"]').trigger('click');
      await wrapper
        .find('[data-ia-outros="escondidos"] button')
        .trigger('click');
      await flushPromises();

      expect(wrapper.find('[data-ia-outros="escondidos"]').exists()).toBe(
        false
      );
      await wrapper.find('[data-ia-back]').trigger('click');
      await wrapper.find('[data-ia-back]').trigger('click');
      expect(wrapper.find('[data-ia-primeira]').text()).toContain(
        'Quanto custa?'
      );
    });

    it('voltar sobe uma tela por vez, e só na primeira sai', async () => {
      const wrapper = await abrir();
      await wrapper.find('[data-ia-ajuste="outros"]').trigger('click');
      await wrapper.find('[data-ia-back]').trigger('click');
      expect(topo(wrapper)).toContain('Ajustes deste post');
      await wrapper.find('[data-ia-back]').trigger('click');
      expect(topo(wrapper)).toContain('Tudo pronto');
      expect(wrapper.emitted('back')).toBeUndefined();
      await wrapper.find('[data-ia-back]').trigger('click');
      expect(wrapper.emitted('back')).toHaveLength(1);
    });
  });

  describe('quem responde (#3306)', () => {
    const comComentario = (extra = {}) =>
      painel({ care: 'on', modes: ['comment'], ...extra });
    const ver = async extra => {
      ComentariosIaAPI.getCuidado.mockResolvedValue({
        data: comComentario(extra),
      });
      return montar();
    };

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

    it('o agente parou: o botão abre a página dele', async () => {
      const wrapper = await ver({
        responders: [rede({ motivo: 'porta_parada' })],
      });
      expect(topo(wrapper)).toContain('Ana parou de responder');
      await wrapper.find('[data-ia-botao]').trigger('click');
      expect(push).toHaveBeenCalledWith(
        expect.objectContaining({
          name: 'autonomia_agent_panel',
          params: { agentId: 3 },
        })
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

      expect(recado(wrapper)).toBe(
        'Pronto. Ana já cuida dos comentários novos.'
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
      await wrapper.find('[data-ia-ajustes]').trigger('click');
      await wrapper.find('[data-ia-ajuste="mensagem"]').trigger('click');
      await wrapper.find('[data-ia-dono-next]').trigger('click');
      await flushPromises();
      return wrapper;
    };

    it.each([
      [
        'data-ia-dono-start',
        'Guardar e voltar a cuidar',
        'on',
        'Ana voltou a cuidar',
      ],
      [
        'data-ia-dono-guardar-pausado',
        'Guardar e deixar pausado',
        'paused',
        'Mudança guardada',
      ],
    ])('%s: "%s" deixa %s', async (botao, rotulo, status, aviso) => {
      const wrapper = await irAoFim();
      expect(wrapper.find(`[${botao}]`).text()).toBe(rotulo);

      await wrapper.find(`[${botao}]`).trigger('click');
      await flushPromises();

      expect(ComentariosIaAPI.saveCuidado.mock.lastCall[1].status).toBe(status);
      expect(recado(wrapper)).toContain(aviso);
      expect(topo(wrapper).includes('Você pausou')).toBe(status === 'paused');
    });
  });

  // #4039, #4059: ligar o envio a partir de quem pediu o material termina na janela de mandar, sem mandar nada sozinho.
  it('ligado o envio, a janela de mandar abre para quem já tinha pedido', async () => {
    const pediu = {
      id: '1',
      kind: 'material',
      network: 'instagram',
      author: 'ana',
      text: 'TIME',
      can_send_private: false,
      can_turn_on_private: true,
    };
    const so = {
      care: 'on',
      message: 'Pegue aqui: https://loja.com/e',
      para_quem: 'Todos',
      modes: ['comment'],
    };
    ComentariosIaAPI.getCuidado.mockResolvedValue({
      data: painel({ ...so, to_see: [pediu] }),
    });
    ComentariosIaAPI.previa.mockResolvedValue({ data: null });
    ComentariosIaAPI.saveCuidado.mockResolvedValue({
      data: painel({
        ...so,
        modes: ['comment', 'private'],
        to_see: [
          {
            ...pediu,
            kind: 'material_pending',
            can_send_private: true,
            can_send_all: true,
            can_turn_on_private: false,
          },
        ],
      }),
    });
    const wrapper = await montar();
    expect(topo(wrapper)).toContain('Uma pessoa pediu o material');
    expect(wrapper.find('[data-ia-botao]').text()).toBe('Ligar o envio');
    await wrapper.find('[data-ia-botao]').trigger('click');
    await wrapper.find('[data-ia-dono-next]').trigger('click');
    await wrapper.find('[data-ia-dono-next]').trigger('click');
    await flushPromises();
    await wrapper.find('[data-ia-dono-start]').trigger('click');
    await flushPromises();

    expect(ComentariosIaAPI.saveCuidado.mock.lastCall[1].quem.modes).toEqual([
      'comment',
      'private',
    ]);
    expect(wrapper.find('[data-ia-mandar]').text()).toContain(
      '@ana recebe assim:'
    );
    expect(ComentariosIaAPI.mandarPrivado).not.toHaveBeenCalled();
  });

  it('"Deixar com Ana": um toque lê os comentários de antes', async () => {
    const antes = {
      id: 'c-1',
      network: 'instagram',
      author: 'ana',
      text: 'Link?',
      kind: 'waiting',
    };
    const com = extra => ({
      data: painel({ care: 'on', to_see: [antes], ...extra }),
    });
    ComentariosIaAPI.getCuidado.mockResolvedValue(com());
    ComentariosIaAPI.lerAntigos.mockResolvedValue({});
    const wrapper = await montar();
    expect(topo(wrapper)).toContain('Ana ainda não leu 1 comentário');
    const botao = wrapper.find('[data-ia-botao]');
    expect(botao.text()).toBe('Deixar com Ana');

    ComentariosIaAPI.getCuidado.mockResolvedValue(
      com({ read_old: true, read_old_at: new Date().toISOString() })
    );
    await botao.trigger('click');
    await flushPromises();
    expect(ComentariosIaAPI.lerAntigos).toHaveBeenCalledWith(target);
    expect(topo(wrapper)).toContain('Ana está lendo 1 comentário');
    expect(topo(wrapper)).toContain('Pode sair desta tela.');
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

    expect(topo(wrapper)).toContain('Ana ainda não leu 1 comentário');
    expect(wrapper.find('[data-ia-botao]').exists()).toBe(false);
    expect(wrapper.find('[data-ia-ajustes]').exists()).toBe(false);
    expect(wrapper.find('[data-ia-copiar-link]').exists()).toBe(true);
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

  const falhaCom = (status, error) =>
    Object.assign(new Error('x'), { response: { status, data: { error } } });

  it.each([
    [422, 'no_post', 'não aparece numa rede', 0],
    [404, 'ad_not_found', 'Não achei este anúncio', 0],
    [422, 'no_inbox', 'Conecte a caixa', 1],
    [422, 'needs_login', 'Entre de novo na Meta', 1],
  ])(
    'erro %s %s: diz o motivo, sem "Tentar de novo"; faltando a caixa, leva a conectar',
    async (status, codigo, texto, conectar) => {
      ComentariosIaAPI.getCuidado.mockRejectedValue(falhaCom(status, codigo));
      const wrapper = await montar({ origin: 'anuncio' });

      expect(wrapper.find('[data-ia-error]').text()).toContain(texto);
      expect(wrapper.find('[data-ia-tentar]').exists()).toBe(false);
      expect(wrapper.findAll('[data-ia-conectar-caixa]')).toHaveLength(
        conectar
      );
    }
  );

  it('erro 404 not_connected no anúncio: diz qual conexão caiu, com o botão que leva a ela', async () => {
    ComentariosIaAPI.getCuidado.mockRejectedValue(
      falhaCom(404, 'not_connected')
    );
    const wrapper = await montar({ origin: 'anuncio' });

    expect(wrapper.find('[data-ia-error]').exists()).toBe(false);
    expect(wrapper.find('[data-ia-painel-problem]').text()).toContain(
      'Os Anúncios da Meta desconectaram'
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
      'O Instagram não respondeu.'
    );
    expect(wrapper.find('[data-ia-error] button').exists()).toBe(true);
  });

  it('no anúncio, o erro genérico não fala em "post"', async () => {
    ComentariosIaAPI.getCuidado.mockRejectedValue(
      Object.assign(new Error('x'), { response: { status: 500 } })
    );
    const wrapper = await montar({ origin: 'anuncio' });

    const texto = wrapper.find('[data-ia-error]').text();
    expect(texto).toContain('Não deu para abrir agora');
    expect(texto).not.toContain('post');
  });

  it('Painel sem a lista (status needs_login): o aviso diz o motivo', async () => {
    ComentariosIaAPI.getCuidado.mockResolvedValue({
      data: painel({ care: 'on', para_quem: 'x', status: 'needs_login' }),
    });
    const wrapper = await montar({ origin: 'anuncio' });

    const aviso = wrapper.find('[data-ia-error]');
    expect(aviso.text()).toContain('Entre de novo na Meta');
    expect(wrapper.findAll('[data-heroi]')).toHaveLength(1);
  });

  it('Anúncios da Meta sem conexão: o aviso leva a conectar, ou diz a quem pedir', async () => {
    ComentariosIaAPI.getCuidado.mockResolvedValue({
      data: painel({ care: 'on', para_quem: 'x', status: 'not_connected' }),
    });
    const wrapper = await montar({ origin: 'anuncio' });
    expect(wrapper.find('[data-ia-painel-connect]').text()).toBe(
      'Conectar os Anúncios'
    );

    chaves.faltam = ['meta_ads_manage'];
    const semAcesso = await montar({ origin: 'anuncio' });
    expect(semAcesso.find('[data-ia-painel-connect]').exists()).toBe(false);
    expect(semAcesso.find('[data-ia-painel-problem]').text()).toContain(
      'Mande o link desta tela'
    );
  });

  it('Painel sem a lista (Meta fora do ar): o aviso oferece tentar de novo', async () => {
    ComentariosIaAPI.getCuidado
      .mockResolvedValueOnce({
        data: painel({ care: 'on', status: 'meta_unavailable' }),
      })
      .mockResolvedValueOnce({ data: painel({ care: 'on', status: 'ready' }) });
    const wrapper = await montar({ origin: 'anuncio' });

    await wrapper.find('[data-ia-tentar]').trigger('click');
    await flushPromises();
    expect(wrapper.find('[data-ia-error]').exists()).toBe(false);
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
    expect(topo(wrapper)).toContain('Tudo pronto');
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
