import { KeepAlive, h, reactive, ref } from 'vue';
import { mount, flushPromises, enableAutoUnmount } from '@vue/test-utils';
import ConectarFacebook from '../ConectarFacebook.vue';
import { PAGINA, criarLoja, destino, global } from './apoio';

// #3911 — Conectar a Página do Facebook: a janela, a escolha da Página, o canal criado e cada caminho que não conecta, com
// a saída na tela.

vi.mock('vue-i18n', async () => {
  const apoio = await import('./apoio');
  return {
    useI18n: () => ({ t: apoio.traduzir, locale: { value: 'pt_BR' } }),
    I18nT: apoio.I18nT,
  };
});

const { rota, replace, preparar, login, buscar, equipe } = vi.hoisted(() => ({
  rota: {
    name: 'settings_inboxes_page_channel',
    params: { accountId: '7', sub_page: 'facebook' },
    query: {},
  },
  replace: vi.fn(),
  preparar: vi.fn(),
  login: vi.fn(),
  buscar: vi.fn(),
  equipe: vi.fn(),
}));
vi.mock('dashboard/api/inboxMembers', () => ({ default: { show: equipe } }));
vi.mock('vue-router', () => ({
  useRoute: () => rota,
  useRouter: () => ({
    push: vi.fn(),
    replace,
    resolve: ({ name }) => ({ href: `/endereco-de/${name}` }),
  }),
}));
vi.mock('dashboard/composables/useFacebookPageConnect', () => ({
  FACEBOOK_NOT_CONFIGURED: 'FacebookNotConfigured',
  useFacebookPageConnect: () => ({
    preloadSdk: preparar,
    loginWithPermissions: login,
    fetchPages: buscar,
  }),
}));

enableAutoUnmount(afterEach);

const TUDO = ['pages_messaging', 'pages_manage_metadata', 'pages_show_list'];
const LOJA = { id: '900', name: 'Loja Exemplo', access_token: 'chave-loja' };
const FILIAL = { id: '901', name: 'Filial Centro', access_token: 'chave-fil' };
const estado = reactive({ caixas: [] });
const criar = vi.fn();
const buscarCanais = vi.fn();

const paginas = (...lista) =>
  buscar.mockResolvedValue({ userAccessToken: 'longa', pages: lista });
const falha = (status, data) =>
  Object.assign(new Error('falhou'), status && { response: { status, data } });

const montar = async (props = {}) => {
  const wrapper = mount(ConectarFacebook, {
    props,
    global: global(
      criarLoja(estado, {
        'inboxes/createFBChannel': (_, dados) => criar(dados),
        'inboxes/get': buscarCanais,
      }),
      { MolduraDaJornada: false }
    ),
    attachTo: document.body,
  });
  await flushPromises();
  return wrapper;
};
const tocar = async (wrapper, alvo) => {
  await wrapper.find(alvo).trigger('click');
  await flushPromises();
};
const entrar = wrapper => tocar(wrapper, '[data-entrar-no-facebook]');
const conectar = async wrapper => {
  await wrapper.find('[data-escolher-pagina]').trigger('submit');
  await flushPromises();
};
const fase = wrapper =>
  wrapper.find('[data-conectar-facebook]').attributes('data-estado');

describe('ConectarFacebook', () => {
  beforeEach(() => {
    window.history.replaceState({}, '', '/');
    estado.caixas = [];
    estado.papel = 'administrator';
    estado.marcaDosCanais = null;
    [replace, preparar, login, buscar, criar, buscarCanais].forEach(falsa =>
      falsa.mockReset()
    );
    replace.mockResolvedValue();
    preparar.mockResolvedValue();
    login.mockResolvedValue({ token: 'curta', granted: TUDO });
    buscarCanais.mockReturnValue(true);
    equipe.mockReset();
    equipe.mockResolvedValue({ data: { payload: [] } });
    criar.mockResolvedValue({ id: 71 });
    paginas(LOJA);
  });
  afterEach(() => {
    vi.useRealTimers();
  });

  it('uma Página só: confirma o nome, cria o canal com ele e segue para Quem atende', async () => {
    const wrapper = await montar();
    expect(wrapper.find('h1').text()).toBe(
      'Conecte as mensagens da sua Página'
    );
    await entrar(wrapper);
    expect(login).toHaveBeenCalledWith({ askAgain: false });
    expect(buscar).toHaveBeenCalledWith('curta');
    expect(wrapper.find('h1').text()).toBe('Confirme a Página');
    // Uma Página só não é escolha: nada de bolinha.
    expect(wrapper.find('input[type="radio"]').exists()).toBe(false);
    expect(wrapper.find('[data-conectar-a-pagina]').text()).toBe(
      'Conectar Loja Exemplo'
    );
    await conectar(wrapper);
    expect(criar).toHaveBeenCalledWith({
      user_access_token: 'longa',
      page_access_token: 'chave-loja',
      page_id: '900',
      inbox_name: 'Loja Exemplo',
    });
    expect(buscarCanais).toHaveBeenCalled();
    expect(replace).toHaveBeenCalledWith(
      expect.objectContaining({
        name: 'settings_inboxes_quem_atende',
        params: expect.objectContaining({ inbox_id: 71 }),
      })
    );
  });

  it('a janela fechou antes do fim: diz, e o botão abre de novo', async () => {
    login.mockResolvedValueOnce(null);
    const wrapper = await montar();
    await entrar(wrapper);
    expect(fase(wrapper)).toBe('fechou');
    expect(wrapper.text()).toContain('o navegador bloqueou a janela');
    // O foco vai ao que aconteceu, para o leitor de tela ler.
    expect(document.activeElement.textContent).toContain(
      'O Facebook fechou antes do fim'
    );
    await tocar(wrapper, '[data-abrir-de-novo]');
    expect(fase(wrapper)).toBe('escolher');
  });

  it('a janela atrás da tela: depois de 20 s oferece abrir de novo, e a antiga que termina vale igual', async () => {
    vi.useFakeTimers();
    const janelas = [];
    login.mockImplementation(
      () =>
        new Promise(resolve => {
          janelas.push(resolve);
        })
    );
    const wrapper = await montar();
    await entrar(wrapper);
    expect(fase(wrapper)).toBe('janela');
    expect(wrapper.find('[data-nao-ve-a-janela]').exists()).toBe(false);
    await vi.advanceTimersByTimeAsync(20000);
    await tocar(wrapper, '[data-abrir-de-novo]');
    expect(janelas).toHaveLength(2);
    // A primeira fecha: a segunda ainda está aberta, então a tela não diz que fechou.
    janelas[0](null);
    await flushPromises();
    expect(fase(wrapper)).toBe('janela');
    janelas[1]({ token: 'curta', granted: TUDO });
    await flushPromises();
    expect(fase(wrapper)).toBe('escolher');
  });

  it('o Facebook não carregou: carregar de novo volta ao começo', async () => {
    preparar.mockRejectedValueOnce(new Error('bloqueado'));
    const wrapper = await montar();
    expect(fase(wrapper)).toBe('nao-carregou');
    await tocar(wrapper, '[data-carregar-de-novo]');
    expect(fase(wrapper)).toBe('inicio');
  });

  it('o bloqueador deixa o Facebook sem resposta: em 15 s a tela diz', async () => {
    vi.useFakeTimers();
    preparar.mockReturnValue(new Promise(() => {}));
    const wrapper = await montar();
    await entrar(wrapper);
    expect(fase(wrapper)).toBe('abrindo');
    await vi.advanceTimersByTimeAsync(15000);
    expect(fase(wrapper)).toBe('nao-carregou');
    expect(login).not.toHaveBeenCalled();
  });

  it.each(['pages_messaging', 'pages_manage_metadata'])(
    'sem liberar %s, para antes de criar um canal mudo e pede de novo no Facebook',
    async falta => {
      login.mockResolvedValueOnce({
        token: 'curta',
        granted: TUDO.filter(nome => nome !== falta),
      });
      const wrapper = await montar();
      await entrar(wrapper);
      expect(fase(wrapper)).toBe('faltou');
      expect(buscar).not.toHaveBeenCalled();
      await tocar(wrapper, '[data-entrar-de-novo]');
      expect(login).toHaveBeenLastCalledWith({ askAgain: true });
      expect(fase(wrapper)).toBe('escolher');
    }
  );

  it('o Facebook não disse o que foi liberado: segue', async () => {
    login.mockResolvedValue({ token: 'curta', granted: null });
    const wrapper = await montar();
    await entrar(wrapper);
    expect(fase(wrapper)).toBe('escolher');
  });

  it('a lista que falha uma vez vem na segunda, sem a pessoa tocar em nada', async () => {
    vi.useFakeTimers();
    buscar.mockRejectedValueOnce(new Error('meta'));
    const wrapper = await montar();
    await entrar(wrapper);
    expect(fase(wrapper)).toBe('buscando');
    await vi.advanceTimersByTimeAsync(2000);
    expect(fase(wrapper)).toBe('escolher');
  });

  it('a lista não veio: busca outra vez com a entrada já feita, e só depois pede para entrar de novo', async () => {
    vi.useFakeTimers();
    buscar.mockRejectedValue(new Error('meta'));
    const wrapper = await montar();
    await entrar(wrapper);
    await vi.advanceTimersByTimeAsync(2000);
    expect(fase(wrapper)).toBe('nao-buscou');
    expect(wrapper.find('[data-entrar-de-novo]').exists()).toBe(false);
    await tocar(wrapper, '[data-buscar-de-novo]');
    await vi.advanceTimersByTimeAsync(2000);
    expect(login).toHaveBeenCalledTimes(1);
    expect(buscar).toHaveBeenLastCalledWith('curta');
    expect(fase(wrapper)).toBe('nao-buscou');
    expect(wrapper.find('[data-buscar-de-novo]').exists()).toBe(false);
    await tocar(wrapper, '[data-entrar-de-novo]');
    await vi.advanceTimersByTimeAsync(2000);
    expect(login).toHaveBeenCalledTimes(2);
    expect(wrapper.find('[data-buscar-de-novo]').exists()).toBe(true);
  });

  it('nenhuma Página: os três casos e a entrada que volta a perguntar', async () => {
    paginas();
    const wrapper = await montar();
    await entrar(wrapper);
    expect(fase(wrapper)).toBe('nenhuma');
    expect(wrapper.findAll('[data-nenhuma] li')).toHaveLength(3);
    expect(wrapper.find('[data-criar-pagina]').attributes('href')).toBe(
      'https://www.facebook.com/pages/create'
    );
    await tocar(wrapper, '[data-entrar-de-novo]');
    expect(login).toHaveBeenLastCalledWith({ askAgain: true });
  });

  it('limite do plano: o admin vê o plano; os outros, a quem pedir', async () => {
    criar.mockRejectedValue(falha(402));
    const wrapper = await montar();
    await entrar(wrapper);
    await conectar(wrapper);
    expect(fase(wrapper)).toBe('limite');
    expect(destino(wrapper.find('[data-ver-o-plano]')).name).toBe(
      'billing_settings_index'
    );
    estado.papel = 'agent';
    await flushPromises();
    expect(wrapper.find('[data-ver-o-plano]').exists()).toBe(false);
    expect(wrapper.text()).toContain('peça a quem administra a conta');
  });

  it('o servidor não criou: tenta a mesma Página, sem entrar no Facebook de novo', async () => {
    criar.mockRejectedValueOnce(falha(422, { error_code: 'nao_criou' }));
    const wrapper = await montar();
    await entrar(wrapper);
    await conectar(wrapper);
    expect(fase(wrapper)).toBe('nao-terminou');
    await tocar(wrapper, '[data-tentar-de-novo]');
    expect(login).toHaveBeenCalledTimes(1);
    expect(criar).toHaveBeenCalledTimes(2);
    expect(replace).toHaveBeenCalledTimes(1);
  });

  it('não criou de novo: entrar outra vez no Facebook; na terceira, o suporte vem na frente', async () => {
    criar.mockRejectedValue(falha(422, { error_code: 'nao_criou' }));
    const wrapper = await montar();
    await entrar(wrapper);
    await conectar(wrapper);
    await tocar(wrapper, '[data-tentar-de-novo]');
    expect(fase(wrapper)).toBe('nao-terminou');
    expect(wrapper.find('[data-tentar-de-novo]').exists()).toBe(false);
    expect(wrapper.text()).not.toContain('não precisa entrar no Facebook');
    await tocar(wrapper, '[data-entrar-de-novo]');
    expect(login).toHaveBeenCalledTimes(2);
    expect(fase(wrapper)).toBe('escolher');
    await conectar(wrapper);
    expect(wrapper.find('[data-tentar-de-novo]').exists()).toBe(false);
    expect(wrapper.text()).toContain('O suporte resolve isso com você.');
    expect(wrapper.text()).not.toContain('não precisa entrar no Facebook');
    expect(wrapper.find('[data-entrar-de-novo]').exists()).toBe(true);
  });

  it('o pedido pendurado, sem resposta nem erro: em 1 min confere a lista e segue com o canal', async () => {
    vi.useFakeTimers();
    criar.mockReturnValue(new Promise(() => {}));
    const wrapper = await montar();
    await entrar(wrapper);
    await conectar(wrapper);
    await vi.advanceTimersByTimeAsync(59000);
    expect(replace).not.toHaveBeenCalled();
    estado.caixas = [PAGINA];
    await vi.advanceTimersByTimeAsync(1000);
    expect(replace).toHaveBeenCalledTimes(1);
    expect(criar).toHaveBeenCalledTimes(1);
  });

  it('a lista de Páginas pendurada: em 30 s diz e dá o entrar de novo', async () => {
    vi.useFakeTimers();
    buscar.mockReturnValue(new Promise(() => {}));
    const wrapper = await montar();
    await entrar(wrapper);
    await vi.advanceTimersByTimeAsync(30000);
    expect(fase(wrapper)).toBe('nao-buscou');
  });

  it('sem resposta, mas o canal nasceu: acha na lista e segue sozinha, sem criar outro', async () => {
    vi.useFakeTimers();
    criar.mockRejectedValue(falha());
    const wrapper = await montar();
    await entrar(wrapper);
    await conectar(wrapper);
    expect(fase(wrapper)).toBe('conectando');
    estado.caixas = [PAGINA];
    await vi.advanceTimersByTimeAsync(5000);
    expect(replace).toHaveBeenCalledWith(
      expect.objectContaining({
        params: expect.objectContaining({ inbox_id: 71 }),
      })
    );
    expect(criar).toHaveBeenCalledTimes(1);
  });

  it('sem resposta e sem canal em 30 s: diz que não terminou', async () => {
    vi.useFakeTimers();
    criar.mockRejectedValue(falha(504));
    const wrapper = await montar();
    await entrar(wrapper);
    await conectar(wrapper);
    await vi.advanceTimersByTimeAsync(20000);
    expect(wrapper.find('[data-demorando]').text()).toContain('segue sozinha');
    await vi.advanceTimersByTimeAsync(10000);
    expect(fase(wrapper)).toBe('nao-terminou');
    expect(replace).not.toHaveBeenCalled();
  });

  it('o canal do pedido sem resposta nasceu depois: tentar de novo segue com ele, sem dizer que foi outra pessoa', async () => {
    vi.useFakeTimers();
    criar.mockRejectedValueOnce(falha(504));
    const wrapper = await montar();
    await entrar(wrapper);
    await conectar(wrapper);
    await vi.advanceTimersByTimeAsync(30000);
    estado.caixas = [PAGINA];
    criar.mockRejectedValueOnce(
      falha(422, { error_code: 'pagina_ja_conectada' })
    );
    await tocar(wrapper, '[data-tentar-de-novo]');
    expect(replace).toHaveBeenCalledTimes(1);
  });

  it('outra pessoa conectou a mesma Página: diz que já atende, leva ao canal, e as outras só se a pessoa quiser', async () => {
    equipe.mockResolvedValue({ data: { payload: [{ id: 1 }] } });
    paginas(LOJA, FILIAL);
    const wrapper = await montar();
    await entrar(wrapper);
    await wrapper.find('input[value="900"]').setValue();
    estado.caixas = [PAGINA];
    criar.mockRejectedValueOnce(
      falha(422, { error_code: 'pagina_ja_conectada' })
    );
    await conectar(wrapper);
    expect(fase(wrapper)).toBe('escolher');
    expect(replace).not.toHaveBeenCalled();
    expect(wrapper.find('[data-acabou-de-entrar]').text()).toContain(
      'A Página Loja Exemplo já atende por aqui'
    );
    expect(wrapper.find('h1').text()).toBe('A Página já está conectada');
    expect(destino(wrapper.find('[data-abrir-o-canal]')).params.inboxId).toBe(
      71
    );
    expect(wrapper.find('[data-conectar-a-pagina]').exists()).toBe(false);
    await tocar(wrapper, '[data-outra]');
    expect(wrapper.find('h1').text()).toBe('Escolha a Página');
    expect(wrapper.find('[data-ja-canal]').text()).toContain('Loja Exemplo');
    expect(wrapper.find('[data-conectar-a-pagina]').text()).toContain('Filial');
  });

  it('a Página já é canal e ninguém atende ainda (o servidor gravou e falhou em seguida): segue para Quem atende', async () => {
    vi.useFakeTimers();
    criar.mockRejectedValueOnce(
      falha(422, { error_code: 'pagina_ja_conectada' })
    );
    const wrapper = await montar();
    await entrar(wrapper);
    await conectar(wrapper);
    // A lista ainda não trouxe o canal: a tela busca de novo, sem criar outro.
    expect(replace).not.toHaveBeenCalled();
    estado.caixas = [PAGINA];
    await vi.advanceTimersByTimeAsync(5000);
    expect(equipe).toHaveBeenCalledWith(71);
    expect(replace).toHaveBeenCalledTimes(1);
    expect(criar).toHaveBeenCalledTimes(1);
  });

  it('a Página já é canal e a equipe não veio: Quem atende busca de novo, em vez de dizer que já atende', async () => {
    equipe.mockRejectedValue(new Error('sem rede'));
    const wrapper = await montar();
    await entrar(wrapper);
    estado.caixas = [PAGINA];
    criar.mockRejectedValueOnce(
      falha(422, { error_code: 'pagina_ja_conectada' })
    );
    await conectar(wrapper);
    expect(replace).toHaveBeenCalledTimes(1);
  });

  it('o canal nasceu e a lista ficou pendurada: em 10 s segue assim mesmo, e as configurações do canal não ficam só girando', async () => {
    vi.useFakeTimers();
    const wrapper = await montar();
    await entrar(wrapper);
    buscarCanais.mockReturnValue(new Promise(() => {}));
    await conectar(wrapper);
    await vi.advanceTimersByTimeAsync(10000);
    expect(replace).toHaveBeenCalledTimes(1);
    expect(estado.marcaDosCanais).toEqual({ isFetching: false });
  });

  it('a criação responde depois do prazo e a lista falha: o canal guardado vale', async () => {
    vi.useFakeTimers();
    criar.mockReturnValue(new Promise(() => {}));
    const wrapper = await montar();
    await entrar(wrapper);
    buscarCanais.mockReturnValue(false);
    await conectar(wrapper);
    await vi.advanceTimersByTimeAsync(61000);
    estado.caixas = [PAGINA];
    await vi.advanceTimersByTimeAsync(5000);
    expect(replace).toHaveBeenCalledTimes(1);
  });

  it('o canal nasceu e Quem atende não abriu: não diz que falhou, e dá o Continuar', async () => {
    replace.mockRejectedValue(new Error('arquivo velho'));
    const wrapper = await montar();
    await entrar(wrapper);
    await conectar(wrapper);
    expect(fase(wrapper)).toBe('falta-abrir');
    expect(wrapper.find('[data-falta-abrir]').text()).toContain(
      'A Página Loja Exemplo conectou'
    );
    expect(wrapper.find('[data-tentar-de-novo]').exists()).toBe(false);
  });

  it('o roteador recusa a ida sem falhar: também dá o Continuar', async () => {
    replace.mockResolvedValue({ type: 4 });
    const wrapper = await montar();
    await entrar(wrapper);
    await conectar(wrapper);
    expect(fase(wrapper)).toBe('falta-abrir');
  });

  it('a escolha que fecha a janela no meio pode voltar às Páginas que já vieram', async () => {
    const wrapper = await montar();
    await entrar(wrapper);
    await tocar(wrapper, '[data-mostrar-mais]');
    login.mockResolvedValueOnce(null);
    await tocar(wrapper, '[data-entrar-de-novo]');
    expect(fase(wrapper)).toBe('fechou');
    await tocar(wrapper, '[data-voltar-as-paginas]');
    expect(fase(wrapper)).toBe('escolher');
  });

  it('voltou de "Não é esta Página?": diz que desfez, limpa o sinal e espera o toque para abrir a janela', async () => {
    window.history.replaceState({}, '', '/canal/facebook?de_novo=1');
    const wrapper = await montar();
    expect(fase(wrapper)).toBe('desfez');
    expect(wrapper.text()).toContain('Editar acesso');
    expect(window.location.search).toBe('');
    expect(login).not.toHaveBeenCalled();
    await tocar(wrapper, '[data-entrar-de-novo]');
    expect(login).toHaveBeenCalledWith({ askAgain: true });
  });

  it('o segundo "Não é esta Página?": a cópia guardada não gasta o sinal, e a que volta para a tela o lê', async () => {
    const naVista = ref(true);
    const wrapper = mount(
      {
        render: () =>
          h(KeepAlive, () => (naVista.value ? h(ConectarFacebook) : h('i'))),
      },
      {
        global: global(criarLoja(estado, { 'inboxes/get': buscarCanais }), {
          MolduraDaJornada: false,
        }),
      }
    );
    await flushPromises();
    expect(fase(wrapper)).toBe('inicio');
    naVista.value = false;
    await flushPromises();
    window.history.replaceState({}, '', '/canal/facebook?de_novo=1');
    naVista.value = true;
    await flushPromises();
    expect(fase(wrapper)).toBe('desfez');
  });

  it('quem saiu da tela com o canal sendo criado não é levado a lugar nenhum', async () => {
    let responder;
    criar.mockReturnValue(
      new Promise(resolve => {
        responder = resolve;
      })
    );
    const wrapper = await montar();
    await entrar(wrapper);
    await conectar(wrapper);
    wrapper.unmount();
    responder({ id: 71 });
    await flushPromises();
    expect(replace).not.toHaveBeenCalled();
  });

  it('fora do ar: o suporte e a volta aos canais, sem o botão do Facebook', async () => {
    const wrapper = await montar({ foraDoAr: true });
    expect(fase(wrapper)).toBe('fora');
    expect(preparar).not.toHaveBeenCalled();
    expect(wrapper.find('[data-entrar-no-facebook]').exists()).toBe(false);
    expect(wrapper.find('[data-pedir-ajuda]').attributes('data-motivo')).toBe(
      'FORA'
    );
    expect(wrapper.find('[data-voltar-aos-canais]').exists()).toBe(true);
  });
});
