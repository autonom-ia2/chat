import { mount, flushPromises } from '@vue/test-utils';
import { createStore } from 'vuex';
import EscolhaDoCanalPorta from '../adicionar/EscolhaDoCanalPorta.vue';

// #3649 — o rollback é desligar a flag: sem ela, a escolha de sempre e o cabeçalho "Caixas de Entrada" voltam iguais.

const { rota, replace } = vi.hoisted(() => ({
  rota: { name: 'settings_inbox_new', params: { accountId: '7' }, query: {} },
  replace: vi.fn(),
}));
vi.mock('vue-router', () => ({
  useRoute: () => rota,
  useRouter: () => ({ replace }),
}));

const flag = { ligada: false, contaCarregada: true, email: false };
const getter = () => (contaId, nome) =>
  contaId === 7 &&
  ((nome === 'adicionar_canal_novo' && flag.ligada) ||
    (nome === 'conectar_email_novo' && flag.email));
const conta = () => id =>
  id === 7 && flag.contaCarregada ? { id: 7, features: {} } : {};

vi.mock('dashboard/store', () => ({
  default: {
    get getters() {
      return { 'accounts/isFeatureEnabledonAccount': getter() };
    },
  },
}));

const busca = vi.fn();
const montar = () =>
  mount(EscolhaDoCanalPorta, {
    global: {
      plugins: [
        createStore({
          getters: {
            'accounts/isFeatureEnabledonAccount': getter,
            'accounts/getAccount': conta,
          },
          actions: { 'accounts/get': busca },
        }),
      ],
      mocks: { $t: chave => chave },
      stubs: {
        AdicionarCanalPage: { template: '<div data-tela-nova />' },
        ChannelList: { template: '<div data-tela-antiga />' },
      },
    },
  });

describe('EscolhaDoCanalPorta', () => {
  beforeEach(() => {
    flag.contaCarregada = true;
    flag.email = false;
    rota.query = {};
    replace.mockReset();
    window.sessionStorage.clear();
  });

  it('antes de a conta chegar (F5), nenhuma das duas: a antiga apagaria o ?oauth_error', () => {
    flag.contaCarregada = false;
    busca.mockImplementation(() => new Promise(() => {}));
    const wrapper = montar();
    expect(busca).toHaveBeenCalled();
    expect(wrapper.find('[data-tela-antiga]').exists()).toBe(false);
    expect(wrapper.find('[data-tela-nova]').exists()).toBe(false);
    expect(wrapper.find('[data-conta-nao-carregou]').exists()).toBe(false);
  });

  it('se a conta não chega, diz isso e busca de novo, sem tela em branco', async () => {
    flag.contaCarregada = false;
    busca.mockReset();
    busca.mockResolvedValue();
    const wrapper = montar();
    await flushPromises();
    expect(wrapper.find('[data-conta-nao-carregou]').exists()).toBe(true);
    await wrapper.find('[data-buscar-conta]').trigger('click');
    expect(busca).toHaveBeenCalledTimes(2);
  });

  it('com a flag desligada, a escolha de sempre', () => {
    flag.ligada = false;
    const wrapper = montar();
    expect(wrapper.find('[data-tela-antiga]').exists()).toBe(true);
    expect(wrapper.find('[data-tela-nova]').exists()).toBe(false);
  });

  it('com a flag ligada, a tela nova', () => {
    flag.ligada = true;
    const wrapper = montar();
    expect(wrapper.find('[data-tela-nova]').exists()).toBe(true);
  });

  // #3793 PR 5: a volta do login começado na jornada do e-mail segue para ela, com o código do erro.
  describe('a volta do login do e-mail', () => {
    const guardarLogin = () =>
      window.sessionStorage.setItem(
        'conectarEmail:login',
        JSON.stringify({ provedor: 'google', email: 'a@b.com', em: Date.now() })
      );

    it('com o login guardado nesta aba, vai à jornada do e-mail com o erro', () => {
      flag.email = true;
      guardarLogin();
      rota.query = { oauth_error: 'access_denied' };
      const wrapper = montar();
      expect(replace).toHaveBeenCalledWith({
        name: 'settings_inboxes_page_channel',
        params: { accountId: '7', sub_page: 'email' },
        query: { oauth_error: 'access_denied' },
      });
      expect(wrapper.find('[data-tela-antiga]').exists()).toBe(false);
    });

    it('a aprovação do administrador vai à jornada mesmo de outro navegador', () => {
      flag.email = true;
      rota.query = { oauth_aviso: 'admin_consent' };
      montar();
      expect(replace).toHaveBeenCalled();
    });

    it('sem o login guardado (canal antigo, outra aba), o erro fica na tela de sempre', () => {
      flag.ligada = false;
      flag.email = true;
      rota.query = { oauth_error: 'access_denied' };
      const wrapper = montar();
      expect(replace).not.toHaveBeenCalled();
      expect(wrapper.find('[data-tela-antiga]').exists()).toBe(true);
    });

    it('com a flag do e-mail desligada, nada muda', () => {
      guardarLogin();
      rota.query = { oauth_error: 'access_denied' };
      montar();
      expect(replace).not.toHaveBeenCalled();
    });
  });
});

describe('cabeçalho da rota de Canais', () => {
  const props = async () => {
    const rotas = (await import('../../inbox.routes')).default.routes;
    const conteudo = rotas.find(r => r.props && r.children?.length);
    return conteudo.props({
      name: 'settings_inbox_new',
      params: { accountId: '7' },
    });
  };

  it('com a flag desligada, mantém o cabeçalho de sempre', async () => {
    flag.ligada = false;
    expect((await props()).headerTitle).toBeTruthy();
  });

  it('com a flag ligada, a tela nova traz o próprio topo', async () => {
    flag.ligada = true;
    expect((await props()).headerTitle).toBe('');
  });
});
