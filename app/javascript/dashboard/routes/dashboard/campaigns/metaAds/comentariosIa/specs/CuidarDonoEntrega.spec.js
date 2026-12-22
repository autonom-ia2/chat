import { flushPromises, mount } from '@vue/test-utils';
import { createI18n } from 'vue-i18n';
import ptBR from 'dashboard/i18n/locale/pt_BR/metaAdsComentariosIa.json';
import { uploadFile } from 'dashboard/helper/uploadHelper';
import CuidarDono from '../CuidarDono.vue';
import { painelDoCuidado, rede } from './painelDoCuidado';

// #3306: como o privado chega a quem comentou. Seguir é sempre escolha do dono: convida (o recomendado), só manda para quem
// segue, ou não fala em seguir. Junto da mensagem, um arquivo e um link.
vi.mock('dashboard/helper/uploadHelper', () => ({ uploadFile: vi.fn() }));
const push = vi.fn();
const rota = { path: '/cuidar', params: {}, query: {} };
vi.mock('vue-router', () => ({
  useRouter: () => ({
    push: (...args) => push(...args),
    replace: vi.fn(),
    resolve: ({ path, query }) => ({
      fullPath: `${path}?${new URLSearchParams(query)}`,
    }),
  }),
  useRoute: () => rota,
}));
vi.mock('dashboard/components-next/contato-relacao/useProximaLigada', () => ({
  useProximaLigada: () => ({ value: false }),
}));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountScopedRoute: (name, params, query) => ({ name, params, query }),
  }),
}));
vi.mock('dashboard/composables/useCanManage', () => ({
  usePermissionGranted: () => ({ value: true }),
}));
vi.mock('dashboard/composables/useAdmin', () => ({
  useAdmin: () => ({ isAdmin: { value: true } }),
}));
vi.mock(
  'dashboard/routes/dashboard/autonomia/agentes/composables/usePermissoesDaJornada',
  () => ({
    usePermissoesDaJornada: () => ({ podeConectarCanal: { value: true } }),
  })
);

const CONVITE = 'Se gostou, siga o nosso perfil 😉';
const painel = (extra = {}) =>
  painelDoCuidado({ follow_available: true, message: 'Oi!', ...extra });

const montadas = [];
const montar = ({ data = painel(), ...props } = {}) => {
  const wrapper = mount(CuidarDono, {
    props: { data, preview: vi.fn().mockResolvedValue(null), ...props },
    global: {
      plugins: [
        createI18n({
          legacy: false,
          locale: 'pt_BR',
          messages: { pt_BR: ptBR },
        }),
      ],
    },
  });
  montadas.push(wrapper);
  return wrapper;
};
const proximo = wrapper => wrapper.find('[data-ia-dono-next]');
const passo = wrapper =>
  wrapper.find('[data-ia-dono]').attributes('data-ia-dono-step');
const opcao = (wrapper, valor) => wrapper.find(`[data-ia-entrega="${valor}"]`);
const avancar = async (wrapper, vezes = 1) => {
  for (let vez = 0; vez < vezes; vez += 1) {
    // eslint-disable-next-line no-await-in-loop
    await proximo(wrapper).trigger('click');
  }
  await flushPromises();
};
const ligar = async wrapper => {
  while (proximo(wrapper).exists()) {
    // eslint-disable-next-line no-await-in-loop
    await avancar(wrapper);
  }
  await wrapper.find('[data-ia-dono-start]').trigger('click');
  return wrapper.emitted('done')[0][0];
};
const escolherArquivo = async (wrapper, arquivo) => {
  const campo = wrapper.find('[data-ia-arquivo-campo]');
  Object.defineProperty(campo.element, 'files', { value: [arquivo] });
  Object.defineProperty(campo.element, 'value', { writable: true, value: '' });
  await campo.trigger('change');
};

describe('CuidarDono: como o privado chega (#3306)', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    rota.query = {};
    sessionStorage.clear();
    // O jsdom não rola a tela.
    Element.prototype.scrollIntoView = vi.fn();
  });
  afterEach(() => {
    montadas.splice(0).forEach(wrapper => wrapper.unmount());
  });

  it('o cuidado novo: 4 passos, com o convite já marcado, e ele vai no fim da mensagem', async () => {
    const wrapper = montar();
    expect(wrapper.text()).toContain('Passo 1 de 4');
    await avancar(wrapper);
    expect(opcao(wrapper, 'invite').attributes('aria-checked')).toBe('true');
    expect(opcao(wrapper, 'invite').text()).toContain('Recomendado');

    await avancar(wrapper, 2);
    const bolha = wrapper.find('[data-ia-dono-bubble]').text();
    expect(bolha).toContain(CONVITE);
    expect(bolha).toContain('Ver o perfil');
    const { message, entrega } = await ligar(wrapper);

    expect(message).toBe('Oi!');
    expect(entrega).toEqual({
      delivery: 'invite',
      invite_text: CONVITE,
      button: null,
      file: null,
    });
  });

  it('não pedir é uma escolha: a mensagem sai sem falar em seguir', async () => {
    const wrapper = montar();
    await avancar(wrapper);
    await opcao(wrapper, 'direct').trigger('click');
    await avancar(wrapper);
    expect(wrapper.find('[data-ia-dono-convite]').exists()).toBe(false);

    const { entrega } = await ligar(wrapper);
    expect(entrega).toEqual({ delivery: 'direct', button: null, file: null });
  });

  it('o cuidado que já existia abre no que está gravado, sem passar a pedir para seguir', async () => {
    const wrapper = montar({
      changing: true,
      data: painel({ care: 'on', modes: ['private'], delivery: 'direct' }),
    });
    await avancar(wrapper);
    expect(opcao(wrapper, 'direct').attributes('aria-checked')).toBe('true');

    const feito = await ligar(wrapper);
    expect(feito.entrega.delivery).toBe('direct');
    expect(feito.ligar).toBe(false);
  });

  it('na Página não há o passo de seguir, e a entrega é direta', async () => {
    const wrapper = montar({
      data: painel({ network: 'facebook', follow_available: false }),
    });
    expect(wrapper.text()).toContain('Passo 1 de 3');

    const { entrega } = await ligar(wrapper);
    expect(entrega).toEqual({ delivery: 'direct', button: null, file: null });
  });

  it('só no comentário, nada do privado é mexido', async () => {
    const wrapper = montar({ data: painel({ modes: ['comment'] }) });
    expect(wrapper.text()).toContain('Passo 1 de 2');

    expect((await ligar(wrapper)).entrega).toBeUndefined();
  });

  describe('só para quem segue', () => {
    const noFim = async (extra = {}, preview = undefined) => {
      const wrapper = montar({
        data: painel({ network: 'both', ...extra }),
        ...(preview && { preview }),
      });
      await avancar(wrapper);
      await opcao(wrapper, 'followers').trigger('click');
      expect(wrapper.find('[data-ia-entrega-aviso]').text()).toContain(
        'O Instagram não aprova'
      );
      expect(wrapper.find('[data-ia-entrega-facebook]').text()).toContain(
        'No Facebook, quem pedir recebe direto'
      );
      await avancar(wrapper, 2);
      return wrapper;
    };
    const tocar = wrapper =>
      wrapper.find('[data-ia-caminho-tocar]').trigger('click');

    it('o dono testa o caminho: sem seguir não recebe, e seguindo recebe', async () => {
      const wrapper = await noFim();
      const conversa = () => wrapper.find('[data-ia-caminho-conversa]').text();

      await tocar(wrapper);
      expect(conversa()).toContain('Falta só um passo');
      await tocar(wrapper);
      expect(conversa()).toContain('Ainda não vi você entre os seguidores');
      expect(wrapper.find('[data-ia-caminho-final]').exists()).toBe(false);
      await tocar(wrapper);

      expect(wrapper.find('[data-ia-caminho-final]').text()).toBe('Oi!');
      expect(wrapper.find('[data-ia-caminho-dica]').text()).toContain(
        'recebe só este texto'
      );
    });

    it('com o link escrito na mensagem, o fim do teste não diz que falta o link', async () => {
      const wrapper = await noFim({
        message: 'Peça por aqui:\nhttps://exemplo.com.br',
      });
      await tocar(wrapper);
      await tocar(wrapper);
      await tocar(wrapper);

      expect(wrapper.find('[data-ia-caminho-dica]').text()).toBe(
        'Fim do teste. É isto que a pessoa recebe.'
      );
    });

    it('os textos do caminho vão inteiros, com o que o dono mudou; vazio volta ao pronto', async () => {
      const preview = vi.fn().mockResolvedValue(null);
      const wrapper = await noFim({}, preview);
      expect(preview.mock.lastCall[2].delivery).toBe('followers');

      await wrapper.find('[data-ia-caminho-mudar="BUTTON"]').trigger('click');
      const [abertura] = wrapper
        .find('[data-ia-caminho-parte="BUTTON"]')
        .findAll('textarea');
      await abertura.setValue('Toca aqui');
      await wrapper.find('[data-ia-caminho-pronto]').trigger('click');
      await wrapper.find('[data-ia-caminho-mudar="FOLLOW"]').trigger('click');
      const [pedido] = wrapper
        .find('[data-ia-caminho-parte="FOLLOW"]')
        .findAll('textarea');
      await pedido.setValue(' ');
      await pedido.trigger('blur');

      const { entrega } = await ligar(wrapper);
      expect(entrega.delivery).toBe('followers');
      expect(entrega.path_texts).toEqual({
        opening: 'Toca aqui',
        opening_button: 'Quero receber',
        ask: expect.stringContaining('Falta só um passo'),
        ask_button: 'Já sigo',
        not_yet: expect.stringContaining('Ainda não vi você'),
      });
    });

    it('um texto longo demais para a mensagem com botão não deixa ligar', async () => {
      const wrapper = await noFim({
        path_texts: {
          opening: 'a'.repeat(641),
          opening_button: 'Quero',
          ask: 'Siga',
          ask_button: 'Já sigo',
          not_yet: 'Ainda não',
        },
      });

      expect(wrapper.find('[data-ia-dono-start]').element.disabled).toBe(true);
    });
  });

  describe('o arquivo e o link', () => {
    const PDF = new File(['x'], 'catalogo.pdf', { type: 'application/pdf' });
    const naMensagem = async props => {
      const wrapper = montar(props);
      await avancar(wrapper, 2);
      return wrapper;
    };

    it('o link escrito na mensagem também é link: sem o aviso de que falta', async () => {
      const wrapper = await naMensagem({
        data: painel({ message: 'Peça por aqui: https://exemplo.com.br' }),
      });
      expect(wrapper.find('[data-ia-dono-so-texto]').exists()).toBe(false);

      await avancar(wrapper);
      expect(wrapper.find('[data-ia-dono-so-texto]').exists()).toBe(false);
    });

    it('a prévia lê com o convite, o link e o arquivo que estão na tela', async () => {
      const preview = vi.fn().mockResolvedValue(null);
      uploadFile.mockResolvedValue({
        fileUrl: 'https://x/c',
        blobId: 'assinado',
      });
      const wrapper = await naMensagem({ preview });
      await escolherArquivo(wrapper, PDF);
      await wrapper.find('[data-ia-botao-criar]').trigger('click');
      await wrapper.find('[data-ia-botao-link]').setValue('loja.com/catalogo');
      await avancar(wrapper);

      expect(preview.mock.lastCall[2]).toMatchObject({
        delivery: 'invite',
        invite_text: CONVITE,
        button: { url: 'https://loja.com/catalogo' },
        file: 'assinado',
      });
    });

    it('o arquivo sobe ao escolher, e só segue depois de pronto', async () => {
      let pronto;
      uploadFile.mockReturnValue(
        new Promise(resolve => {
          pronto = resolve;
        })
      );
      const wrapper = await naMensagem();
      expect(wrapper.find('[data-ia-dono-so-texto]').exists()).toBe(true);
      await escolherArquivo(wrapper, PDF);
      expect(wrapper.find('[data-ia-arquivo-enviando]').exists()).toBe(true);
      expect(proximo(wrapper).element.disabled).toBe(true);

      pronto({ fileUrl: 'https://x/catalogo.pdf', blobId: 'assinado' });
      await flushPromises();
      expect(wrapper.find('[data-ia-arquivo-pronto]').text()).toContain(
        'catalogo.pdf'
      );
      // Com o convite, vai uma mensagem só: o arquivo abre por um botão.
      expect(wrapper.find('[data-ia-arquivo-chega]').text()).toBe(
        'Abre por um botão'
      );

      expect((await ligar(wrapper)).entrega.file).toBe('assinado');
    });

    it('voltar no meio do envio desiste dele, e nada fica preso', async () => {
      uploadFile.mockReturnValue(new Promise(() => {}));
      const wrapper = await naMensagem();
      await escolherArquivo(wrapper, PDF);
      await wrapper.find('[data-ia-dono-previous]').trigger('click');
      await avancar(wrapper);

      expect(uploadFile.mock.lastCall[3].aborted).toBe(true);
      expect(proximo(wrapper).element.disabled).toBe(false);
    });

    it('o envio que falha e o arquivo grande demais dizem o porquê', async () => {
      uploadFile.mockRejectedValue(new Error('x'));
      const wrapper = await naMensagem();
      await escolherArquivo(wrapper, PDF);
      await flushPromises();
      expect(wrapper.find('[data-ia-arquivo-recusado]').text()).toContain(
        'Não consegui enviar o arquivo'
      );

      const outro = await naMensagem();
      uploadFile.mockClear();
      await escolherArquivo(outro, { name: 'a.mp4', size: 41 * 1024 * 1024 });
      expect(outro.find('[data-ia-arquivo-recusado]').text()).toContain(
        'até 40 MB'
      );
      expect(uploadFile).not.toHaveBeenCalled();
    });

    it('o arquivo guardado não é mandado de novo; tirado, vai nulo', async () => {
      const file = {
        name: 'a.pdf',
        type: 'application/pdf',
        size: 1,
        url: 'x',
      };
      const intacto = await naMensagem({ data: painel({ file }) });
      expect((await ligar(intacto)).entrega).not.toHaveProperty('file');

      const tirado = await naMensagem({ data: painel({ file }) });
      await tirado.find('[data-ia-arquivo-tirar]').trigger('click');
      expect((await ligar(tirado)).entrega.file).toBeNull();
    });

    it('link aberto e vazio: "Continuar" mostra o que falta; preenchido, vira o botão', async () => {
      const wrapper = await naMensagem();
      await wrapper.find('[data-ia-botao-criar]').trigger('click');
      await avancar(wrapper);
      expect(passo(wrapper)).toBe('3');
      expect(wrapper.find('[data-ia-botao-link-erro]').text()).toContain(
        'Falta o link'
      );

      await wrapper.find('[data-ia-botao-link]').setValue('loja.com/catalogo');
      const { entrega } = await ligar(wrapper);
      expect(entrega.button).toEqual({
        title: 'Abrir o link',
        url: 'https://loja.com/catalogo',
      });
    });

    it('com botão, a mensagem cabe em 640 letras, contando o convite', async () => {
      const wrapper = await naMensagem();
      const mensagem = wrapper.find('[data-ia-dono-message]');
      await mensagem.setValue('a'.repeat(640 - 2 - [...CONVITE].length));
      expect(wrapper.find('[data-ia-dono-too-long]').exists()).toBe(false);

      await mensagem.setValue('a'.repeat(640));
      expect(wrapper.find('[data-ia-dono-too-long]').exists()).toBe(true);
      expect(proximo(wrapper).element.disabled).toBe(true);
    });
  });

  describe('sair para criar um agente e voltar', () => {
    const montarSemAgente = props =>
      montar({
        data: painel({
          message: '',
          responders: [
            rede({ agente: null, direct: null, motivo: 'sem_porta' }),
          ],
          agents: [],
        }),
        ...props,
      });

    it('a mensagem, a escolha e o link continuam como estavam', async () => {
      const antes = montarSemAgente();
      await antes.find('[data-ia-modo="comment"]').trigger('click');
      await avancar(antes);
      await opcao(antes, 'direct').trigger('click');
      await avancar(antes);
      await antes.find('[data-ia-dono-message]').setValue('A minha mensagem');
      await antes.find('[data-ia-botao-criar]').trigger('click');
      await antes.find('[data-ia-botao-link]').setValue('loja.com');
      await antes.find('[data-ia-dono-previous]').trigger('click');
      await antes.find('[data-ia-dono-previous]').trigger('click');
      await antes.find('[data-ia-modo="comment"]').trigger('click');
      await antes.find('[data-acao="criar"]').trigger('click');
      expect(push).toHaveBeenCalled();
      antes.unmount();

      rota.query = { agente: '7', novo: '1', modos: 'comment,private' };
      const draft = vi.fn();
      const depois = montar({ data: painel({ message: '' }), draft });
      expect(passo(depois)).toBe('2');
      expect(draft).not.toHaveBeenCalled();
      expect(opcao(depois, 'direct').attributes('aria-checked')).toBe('true');
      const { message, entrega } = await ligar(depois);

      expect(message).toBe('A minha mensagem');
      expect(entrega.button.url).toBe('https://loja.com/');
    });

    it('na mudança, sem voltar da criação, vale o que está gravado', () => {
      const antes = montarSemAgente({ changing: true });
      antes.find('[data-acao="criar"]').trigger('click');
      antes.unmount();

      const depois = montar({
        changing: true,
        data: painel({ care: 'on', modes: ['private'], message: 'Gravada' }),
      });
      return avancar(depois, 2).then(() =>
        expect(depois.find('[data-ia-dono-message]').element.value).toBe(
          'Gravada'
        )
      );
    });
  });
});
