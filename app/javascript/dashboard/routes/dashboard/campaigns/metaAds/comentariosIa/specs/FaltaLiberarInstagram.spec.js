import { flushPromises, mount } from '@vue/test-utils';
import { createI18n } from 'vue-i18n';
import ptBR from 'dashboard/i18n/locale/pt_BR/metaAdsComentariosIa.json';
import instagramClient from 'dashboard/api/channel/instagramClient';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import FaltaLiberarInstagram from '../FaltaLiberarInstagram.vue';

// #4093: um passo por vez e sem círculo. Pedir vem antes de entrar; entrar só com o login vencido ou depois que a equipe
// liberou. Dados sintéticos.
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('shared/helpers/clipboard', () => ({ copyTextToClipboard: vi.fn() }));
vi.mock('dashboard/api/channel/instagramClient', () => ({
  default: { generateAuthorization: vi.fn() },
}));
const conta = vi.hoisted(() => ({ flags: [], faltam: [], email: '' }));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountScopedRoute: name => ({ name }),
    isCloudFeatureEnabled: flag => conta.flags.includes(flag),
  }),
}));
vi.mock('dashboard/composables/useCanManage', () => ({
  usePermissionGranted: chave => ({ value: !conta.faltam.includes(chave) }),
}));
vi.mock('vue-router', () => ({
  useRouter: () => ({ push: vi.fn(), replace: vi.fn() }),
  useRoute: () => ({ params: { accountId: '16' }, query: {} }),
}));
vi.mock('dashboard/composables/store', async importOriginal => ({
  ...(await importOriginal()),
  useMapGetter: nome => ({
    value: {
      'inboxes/getInbox': id =>
        id === 7 ? { provider_name: 'loja', channel_id: 3 } : undefined,
      'globalConfig/get': { whatsappConnectionHelpEmail: conta.email },
      getCurrentUser: { available_name: 'Ana' },
      'accounts/getAccount': () => ({ name: 'Loja Exemplo' }),
    }[nome],
  }),
}));

const VOLTA = { purpose: 'post_comentarios', post_id: '1790' };
const LOGIN = { data: { url: 'https://instagram.example/login' } };
const PEDIDO =
  'Liberar os comentários do Instagram @loja. Conta: Loja Exemplo (16). Quem pede: Ana.';
const assign = vi.fn();
const abrir = vi.fn();
const montadas = [];
const montar = (props = {}) => {
  const wrapper = mount(FaltaLiberarInstagram, {
    props: { caixaId: 7, volta: VOLTA, ...props },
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
const estado = wrapper =>
  wrapper.find('[data-falta-liberar]').attributes('data-estado');
const botao = wrapper => wrapper.find('[data-falta-liberar-botao]');
const link = wrapper => wrapper.find('[data-falta-liberar-link]');
const tocar = async alvo => {
  await alvo.trigger('click');
  await flushPromises();
};

describe('FaltaLiberarInstagram (#4093)', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    Object.assign(conta, {
      flags: ['seus_posts', 'seus_posts_comentarios'],
      faltam: [],
      email: 'ajuda@exemplo.com',
    });
    instagramClient.generateAuthorization.mockResolvedValue(LOGIN);
    copyTextToClipboard.mockResolvedValue();
    vi.stubGlobal('open', abrir);
    vi.stubGlobal('location', {
      href: 'https://app.exemplo.com/app/accounts/16/conversations/22',
      origin: 'https://app.exemplo.com',
      assign,
    });
  });
  afterEach(() => {
    montadas.splice(0).forEach(wrapper => wrapper.unmount());
    vi.useRealTimers();
    vi.unstubAllGlobals();
  });

  it('a Meta não concedeu: o passo é pedir, e quem já foi liberado tem o caminho do login', async () => {
    const wrapper = montar();

    expect(estado(wrapper)).toBe('pedir');
    expect(botao(wrapper).text()).toBe('Pedir por e-mail');
    expect(link(wrapper).text()).toBe('Já liberou? Entrar no Instagram');

    await tocar(link(wrapper));
    expect(instagramClient.generateAuthorization).toHaveBeenCalledWith({
      inbox_id: 7,
      return_to: 'meta_ads',
      purpose: 'post_comentarios',
      post_id: '1790',
    });
    expect(assign).toHaveBeenCalledWith(LOGIN.data.url);
  });

  it('tocou em pedir: o e-mail sai pronto; o copiar leva o pedido inteiro, diz por uns segundos, e o endereço fica', async () => {
    vi.useFakeTimers();
    const wrapper = montar();
    await tocar(botao(wrapper));

    const [url] = abrir.mock.calls[0];
    expect(url.startsWith('mailto:ajuda@exemplo.com?subject=')).toBe(true);
    expect(decodeURIComponent(url)).toContain('@loja');
    // A equipe devolve este link: ele abre no Instagram certo, já com o botão de entrar.
    expect(decodeURIComponent(url)).toContain(
      'Depois de liberar, mandem este link: https://app.exemplo.com/app/accounts/16/seus-posts?perfil=instagram-3&liberou=1'
    );
    expect(estado(wrapper)).toBe('pediu');
    expect(wrapper.emitted('pediu')).toHaveLength(1);
    expect(link(wrapper).exists()).toBe(false);

    await tocar(botao(wrapper));
    expect(copyTextToClipboard).toHaveBeenCalledWith(PEDIDO);
    expect(botao(wrapper).text()).toBe('Pedido copiado');
    expect(wrapper.find('[data-falta-liberar-email]').text()).toBe(
      'ajuda@exemplo.com'
    );

    vi.advanceTimersByTime(3000);
    await flushPromises();
    expect(botao(wrapper).text()).toBe('Copiar o pedido');
    expect(estado(wrapper)).toBe('pediu');
  });

  it('sem o e-mail da instalação: o pedido aparece para copiar, e depois a tela diz onde colar', async () => {
    conta.email = '';
    const wrapper = montar();

    expect(estado(wrapper)).toBe('copiar');
    expect(wrapper.find('[data-falta-liberar-pedido]').text()).toBe(PEDIDO);
    await tocar(botao(wrapper));

    expect(copyTextToClipboard).toHaveBeenCalledWith(PEDIDO);
    expect(estado(wrapper)).toBe('copiou');
    expect(wrapper.emitted('pediu')).toHaveLength(1);
    expect(botao(wrapper).text()).toBe('Copiar de novo');
  });

  it('não copiou: continua no pedido, sem dizer que copiou', async () => {
    conta.email = '';
    copyTextToClipboard.mockRejectedValue(new Error('sem permissão'));
    const wrapper = montar();
    await tocar(botao(wrapper));

    expect(estado(wrapper)).toBe('copiar');
    expect(wrapper.emitted('pediu')).toBeUndefined();
  });

  it('o login venceu: entrar resolve; entrou e continua vencido, vira pedido, sem círculo', () => {
    expect(estado(montar({ motivo: 'login' }))).toBe('caiu');
    expect(estado(montar({ motivo: 'login', conexao: 'ok' }))).toBe('pedir');
  });

  it('o link da equipe pede só para entrar; quem já entrou e não leu volta ao pedido', () => {
    const wrapper = montar({ liberou: true });
    expect(estado(wrapper)).toBe('entrar');
    expect(wrapper.find('[data-falta-liberar-texto]').text()).toBe(
      'Entre com o @loja, e os comentários aparecem aqui.'
    );
    const entrou = montar({ liberou: true, conexao: 'ok' });
    expect(estado(entrou)).toBe('pedir');
    expect(link(entrou).exists()).toBe(false);
  });

  it('voltou do login sem conectar: entrar de novo, ou pedir ajuda', async () => {
    const wrapper = montar({ conexao: 'nao_deu' });
    expect(estado(wrapper)).toBe('nao_deu');
    expect(botao(wrapper).text()).toBe('Entrar de novo');

    await tocar(link(wrapper));
    expect(estado(wrapper)).toBe('pedir');
  });

  it('a Meta fora: tenta de novo sozinho uma vez, e só depois diz que não deu, sem abrir o login sozinho mais tarde', async () => {
    vi.useFakeTimers();
    instagramClient.generateAuthorization.mockRejectedValue(new Error('rede'));
    const wrapper = montar({ motivo: 'login' });
    await tocar(botao(wrapper));
    expect(botao(wrapper).text()).toBe('Abrindo o Instagram…');

    await vi.advanceTimersByTimeAsync(3000);
    expect(estado(wrapper)).toBe('nao_deu');
    await vi.advanceTimersByTimeAsync(120000);
    expect(instagramClient.generateAuthorization).toHaveBeenCalledTimes(2);
  });

  it('o servidor recusou o login: tentar de novo não resolve, e o passo vira o pedido', async () => {
    instagramClient.generateAuthorization.mockRejectedValue({
      response: { status: 422, data: {} },
    });
    const wrapper = montar({ motivo: 'login' });
    await tocar(botao(wrapper));

    expect(estado(wrapper)).toBe('pedir');
    // O pedido diz o que houve: foi o login que não abriu.
    await tocar(botao(wrapper));
    expect(decodeURIComponent(abrir.mock.calls[0][0])).toContain(
      'O botão “Entrar no Instagram” não abriu'
    );
  });

  it('já estava no pedido e o login não abriu: a tela diz que não deu, em vez de ficar igual', async () => {
    instagramClient.generateAuthorization.mockRejectedValue({
      response: { status: 422, data: {} },
    });
    const wrapper = montar();
    await tocar(link(wrapper));
    expect(estado(wrapper)).toBe('nao_deu');

    await tocar(link(wrapper));
    expect(estado(wrapper)).toBe('pedir');
    expect(link(wrapper).exists()).toBe(false);
  });

  it('quem não pode liberar copia o link de Seus posts desta caixa, com o texto do motivo', async () => {
    conta.faltam = ['integration_manage'];
    const wrapper = montar();
    expect(estado(wrapper)).toBe('sem_acesso');
    expect(link(wrapper).exists()).toBe(false);

    await tocar(botao(wrapper));
    expect(copyTextToClipboard).toHaveBeenCalledWith(
      'https://app.exemplo.com/app/accounts/16/seus-posts?perfil=instagram-3'
    );
    expect(botao(wrapper).text()).toBe('Link copiado');

    const vencido = montar({ motivo: 'login', liberou: true });
    expect(estado(vencido)).toBe('sem_acesso_caiu');
    expect(vencido.find('[data-falta-liberar-texto]').text()).toBe(
      'Mande o link para quem cuida da conta entrar de novo.'
    );
  });

  it('conta sem Seus posts: o link copiado é o desta tela', async () => {
    conta.faltam = ['inbox_manage'];
    conta.flags = [];
    await tocar(botao(montar()));
    expect(copyTextToClipboard).toHaveBeenCalledWith(
      'https://app.exemplo.com/app/accounts/16/conversations/22'
    );
  });

  it('sem volta (fim da conexão dos Anúncios): só pede, sem o caminho do login', () => {
    const wrapper = montar({ volta: null, caixaId: null, perfil: 'loja' });
    expect(estado(wrapper)).toBe('pedir');
    expect(link(wrapper).exists()).toBe(false);
  });

  it('na conversa começa numa linha; um toque abre e outro fecha', async () => {
    const wrapper = montar({ recolhe: true });
    const linha = wrapper.find('[data-falta-liberar-alternar]');
    expect(linha.text()).toBe('Falta liberar os comentários');
    expect(linha.attributes('aria-expanded')).toBe('false');
    expect(botao(wrapper).exists()).toBe(false);

    await tocar(linha);
    expect(botao(wrapper).exists()).toBe(true);
    await tocar(linha);
    expect(botao(wrapper).exists()).toBe(false);
  });

  it('quem volta do login para a conversa encontra o aviso aberto', () => {
    const wrapper = montar({ recolhe: true, conexao: 'nao_deu' });
    expect(botao(wrapper).text()).toBe('Entrar de novo');
  });
});
