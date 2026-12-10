import { mount } from '@vue/test-utils';
import { createStore } from 'vuex';
import EscolhaDoCanalPorta from '../adicionar/EscolhaDoCanalPorta.vue';

// #3649 — o rollback é desligar a flag: sem ela, a escolha de sempre e o cabeçalho "Caixas de Entrada" voltam iguais.

const rota = { name: 'settings_inbox_new', params: { accountId: '7' } };
vi.mock('vue-router', () => ({ useRoute: () => rota }));

const flag = { ligada: false, contaCarregada: true };
const getter = () => (contaId, nome) =>
  contaId === 7 && nome === 'adicionar_canal_novo' && flag.ligada;
const conta = () => id =>
  id === 7 && flag.contaCarregada ? { id: 7, features: {} } : {};

vi.mock('dashboard/store', () => ({
  default: {
    get getters() {
      return { 'accounts/isFeatureEnabledonAccount': getter() };
    },
  },
}));

const montar = () =>
  mount(EscolhaDoCanalPorta, {
    global: {
      plugins: [
        createStore({
          getters: {
            'accounts/isFeatureEnabledonAccount': getter,
            'accounts/getAccount': conta,
          },
        }),
      ],
      stubs: {
        AdicionarCanalPage: { template: '<div data-tela-nova />' },
        ChannelList: { template: '<div data-tela-antiga />' },
      },
    },
  });

describe('EscolhaDoCanalPorta', () => {
  beforeEach(() => {
    flag.contaCarregada = true;
  });

  it('antes de a conta chegar (F5), nenhuma das duas: a antiga apagaria o ?oauth_error', () => {
    flag.contaCarregada = false;
    const wrapper = montar();
    expect(wrapper.find('[data-tela-antiga]').exists()).toBe(false);
    expect(wrapper.find('[data-tela-nova]').exists()).toBe(false);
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
