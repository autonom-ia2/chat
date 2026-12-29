// #3326 — a conexão do WhatsApp para quem recebeu convite e para o membro da caixa: a mesma tela, cada um com a API dele.
import { flushPromises, mount } from '@vue/test-utils';
import { createStore } from 'vuex';
import InviteConnectionAPI from 'dashboard/api/autonomia/inviteConnection';
import WahaMemberConnectionAPI from 'dashboard/api/wahaMemberConnection';
import InviteConnectionPage from '../InviteConnectionPage.vue';

const { reactive } = await vi.hoisted(() => import('vue'));
let params = {};
let papel;
const replace = vi.fn();
vi.mock('vue-router', () => ({
  useRouter: () => ({ push: vi.fn(), replace }),
  useRoute: () => ({ params }),
}));
vi.mock('dashboard/api/autonomia/inviteConnection', () => ({
  default: { show: vi.fn(), connection: vi.fn() },
}));
vi.mock('dashboard/api/wahaMemberConnection', () => ({
  default: { connection: vi.fn() },
}));

const NS = 'CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO';
const CAIXA = { id: 3, name: 'Vendas', waha_phone_number: '+5511900000003' };
const recusa = status =>
  Object.assign(new Error('recusada'), { response: { status } });

const montar = async (caixas = [CAIXA]) => {
  const wrapper = mount(InviteConnectionPage, {
    global: {
      plugins: [
        createStore({
          getters: {
            'inboxes/getInbox': () => id => caixas.find(c => c.id === id) || {},
            getCurrentAccountId: () => 1,
            getCurrentUser: () => ({
              accounts: [{ id: 1, role: papel, permissions: [papel] }],
            }),
          },
        }),
      ],
      stubs: {
        ConnectionPage: {
          name: 'ConnectionPage',
          props: ['inbox', 'api'],
          template: '<div data-tela />',
        },
      },
    },
  });
  await flushPromises();
  return wrapper;
};
const tela = wrapper => wrapper.findComponent({ name: 'ConnectionPage' });

beforeEach(() => {
  vi.useFakeTimers();
  vi.resetAllMocks();
  params = reactive({ accountId: '1' });
  papel = 'agent';
});
afterEach(() => vi.useRealTimers());

describe('InviteConnectionPage', () => {
  it('sem caixa no endereço: a do convite', async () => {
    InviteConnectionAPI.show.mockResolvedValue({
      data: { inbox: { id: 3, name: 'Vendas' }, connected: false },
    });
    const wrapper = await montar([]);

    expect(tela(wrapper).props()).toEqual({
      inbox: { id: 3, name: 'Vendas' },
      api: InviteConnectionAPI,
    });
  });

  it('sem convite: diz que não há caixa para reconectar', async () => {
    InviteConnectionAPI.show.mockResolvedValue({ data: { inbox: null } });
    const wrapper = await montar();

    expect(tela(wrapper).exists()).toBe(false);
    expect(wrapper.text()).toContain(`${NS}.NENHUMA_CAIXA`);
  });

  it('caixa do endereço que é a do convite: usa a API do convite', async () => {
    params.inboxId = '3';
    InviteConnectionAPI.connection.mockResolvedValue({
      data: { inbox: { id: 3, name: 'Vendas' } },
    });
    const wrapper = await montar();

    expect(tela(wrapper).props('api')).toBe(InviteConnectionAPI);
    expect(tela(wrapper).props('inbox')).toEqual(CAIXA);
    expect(WahaMemberConnectionAPI.connection).not.toHaveBeenCalled();
  });

  it('caixa de que a pessoa é membro: usa a API do membro', async () => {
    params.inboxId = '3';
    InviteConnectionAPI.connection.mockRejectedValue(recusa(404));
    WahaMemberConnectionAPI.connection.mockResolvedValue({ data: {} });
    const wrapper = await montar();

    expect(tela(wrapper).props('api')).toBe(WahaMemberConnectionAPI);
    expect(tela(wrapper).props('inbox')).toEqual(CAIXA);
  });

  it('o servidor recusa as duas: não mostra a conexão', async () => {
    params.inboxId = '3';
    InviteConnectionAPI.connection.mockRejectedValue(recusa(404));
    WahaMemberConnectionAPI.connection.mockRejectedValue(recusa(401));
    const wrapper = await montar();

    expect(tela(wrapper).exists()).toBe(false);
    expect(wrapper.text()).toContain(`${NS}.NENHUMA_CAIXA`);
  });

  it('quem gerencia as caixas e chegou por um link vai para a conexão da caixa', async () => {
    papel = 'administrator';
    params.inboxId = '3';
    InviteConnectionAPI.connection.mockRejectedValue(recusa(404));
    WahaMemberConnectionAPI.connection.mockRejectedValue(recusa(401));
    const wrapper = await montar();

    expect(replace.mock.calls).toEqual([
      [
        {
          name: 'settings_inbox_show',
          params: { accountId: '1', inboxId: '3', tab: 'connection' },
        },
      ],
    ]);
    expect(wrapper.text()).not.toContain(`${NS}.NENHUMA_CAIXA`);
  });

  it('quem gerencia as caixas, sem caixa no endereço nem convite, vai para a lista', async () => {
    papel = 'administrator';
    InviteConnectionAPI.show.mockResolvedValue({ data: { inbox: null } });
    await montar();

    expect(replace).toHaveBeenCalledWith({
      name: 'settings_inbox_list',
      params: { accountId: '1' },
    });
  });

  it('sem resposta: continua carregando e tenta de novo sozinha', async () => {
    params.inboxId = '3';
    InviteConnectionAPI.connection.mockRejectedValueOnce(new Error('rede'));
    const wrapper = await montar();
    expect(wrapper.text()).toContain(`${NS}.SEM_RESPOSTA_AJUDA`);

    InviteConnectionAPI.connection.mockResolvedValue({
      data: { inbox: { id: 3, name: 'Vendas' } },
    });
    await vi.advanceTimersByTimeAsync(3000);
    expect(tela(wrapper).exists()).toBe(true);
  });

  it('saiu da tela antes da resposta: não tenta de novo', async () => {
    params.inboxId = '3';
    let falhar;
    InviteConnectionAPI.connection.mockReturnValue(
      new Promise((_, reject) => {
        falhar = reject;
      })
    );
    const wrapper = await montar();
    wrapper.unmount();
    falhar(new Error('rede'));
    await vi.advanceTimersByTimeAsync(9000);

    expect(InviteConnectionAPI.connection).toHaveBeenCalledTimes(1);
  });

  it('o endereço mudou para outra caixa: a tela acompanha', async () => {
    params.inboxId = '3';
    const outra = { id: 4, name: 'Pós-venda' };
    InviteConnectionAPI.connection.mockImplementation(async id => ({
      data: { inbox: { id, name: 'Do convite' } },
    }));
    const wrapper = await montar([CAIXA, outra]);
    params.inboxId = '4';
    await flushPromises();

    expect(tela(wrapper).props('inbox')).toEqual(outra);
  });
});
