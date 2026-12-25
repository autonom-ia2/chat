import { flushPromises, mount } from '@vue/test-utils';
import { h, reactive, ref } from 'vue';
import PrimeirosPassosAPI from 'dashboard/api/primeirosPassos';
import { podePedirAvisos } from '../useAvisos';
import { usePrimeiroDia } from '../usePrimeiroDia';

const route = reactive({ name: 'home', query: {} });
const conta = ref(1);
const admin = ref(false);
const ligada = ref(true);
const preferencias = ref({});
const guardar = vi.fn();

vi.mock('vue-router', () => ({ useRoute: () => route }));
vi.mock('dashboard/api/primeirosPassos', () => ({
  default: { colega: vi.fn() },
}));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountId: conta,
    isCloudFeatureEnabled: () => ligada.value,
  }),
}));
vi.mock('dashboard/composables/useAdmin', () => ({
  useAdmin: () => ({ isAdmin: admin }),
}));
vi.mock('dashboard/composables/useUISettings', () => ({
  useUISettings: () => ({
    uiSettings: preferencias,
    updateUISettings: guardar,
  }),
}));
vi.mock('../useAvisos', () => ({ podePedirAvisos: vi.fn() }));

const ESPERANDO = { situacao: 'esperando', respondeu: false, conversa: {} };

describe('usePrimeiroDia', () => {
  let tela;
  let wrapper;
  const servidor = PrimeirosPassosAPI.colega;

  const entrar = async () => {
    wrapper = mount({
      setup() {
        tela = usePrimeiroDia();
        return () => h('i');
      },
    });
    await flushPromises();
  };

  beforeEach(() => {
    // Cada teste numa conta: o que já foi dispensado vale até ela entrar de novo.
    conta.value += 1;
    route.name = 'home';
    route.query = {};
    admin.value = false;
    ligada.value = true;
    preferencias.value = {};
    guardar.mockReset();
    podePedirAvisos.mockReturnValue(true);
    servidor.mockReset().mockResolvedValue(ESPERANDO);
  });
  afterEach(() => wrapper.unmount());

  it('abre na entrada, no lugar da lista, e fecha na conversa', async () => {
    await entrar();
    expect(tela.dia).toEqual(ESPERANDO);
    route.name = 'inbox_conversation';
    await flushPromises();
    expect(tela.dia).toBeNull();
  });

  it('pediu uma conversa nova ou um filtro: não cobre', async () => {
    route.query = { comecar: '3' };
    await entrar();
    expect(tela.dia).toBeNull();
    expect(servidor).not.toHaveBeenCalled();
  });

  it('não pergunta nada por um link, para quem administra ou com a função desligada', async () => {
    route.name = 'inbox_conversation';
    await entrar();
    wrapper.unmount();
    route.name = 'home';
    admin.value = true;
    await entrar();
    wrapper.unmount();
    admin.value = false;
    ligada.value = false;
    await entrar();
    expect(servidor).not.toHaveBeenCalled();
    expect(tela.olhando).toBe(false);
  });

  it('o servidor falhou ou demorou: Conversas, como sempre', async () => {
    servidor.mockRejectedValue(new Error('x'));
    await entrar();
    expect(tela.dia).toBeNull();
    expect(tela.olhando).toBe(false);
    wrapper.unmount();

    vi.useFakeTimers();
    conta.value += 1;
    servidor.mockReturnValue(new Promise(() => {}));
    await entrar();
    expect(tela.olhando).toBe(true);
    await vi.advanceTimersByTimeAsync(1500);
    expect(tela.olhando).toBe(false);
    expect(guardar).not.toHaveBeenCalled();
    vi.useRealTimers();
  });

  it('quem está há tempo na conta não espera por isso outra vez', async () => {
    servidor.mockResolvedValue({ situacao: 'fora', de_vez: true });
    preferencias.value = { primeiro_dia: { 999: 'feito' } };
    await entrar();
    expect(tela.dia).toBeNull();
    expect(guardar).toHaveBeenCalledWith({
      primeiro_dia: { 999: 'feito', [conta.value]: 'feito' },
    });
  });

  it('já encerrou: nem pergunta', async () => {
    preferencias.value = { primeiro_dia: { [conta.value]: 'feito' } };
    await entrar();
    expect(servidor).not.toHaveBeenCalled();
  });

  it('ver as conversas encerra; deixar para depois volta na próxima entrada', async () => {
    await entrar();
    tela.depois();
    expect(tela.dia).toBeNull();
    expect(guardar).not.toHaveBeenCalled();
    wrapper.unmount();

    conta.value += 1;
    await entrar();
    tela.encerrar();
    expect(guardar).toHaveBeenCalledWith({
      primeiro_dia: { [conta.value]: 'feito' },
    });
  });

  it('já respondeu alguém: volta uma vez, só para oferecer os avisos', async () => {
    servidor.mockResolvedValue({ situacao: 'em_dia', respondeu: true });
    await entrar();
    expect(tela.dia).not.toBeNull();
    expect(guardar).toHaveBeenCalledTimes(1);
    wrapper.unmount();

    // Tem mais gente esperando: ela segue na lista, sem perder o convite.
    conta.value += 1;
    guardar.mockReset();
    servidor.mockResolvedValue({ ...ESPERANDO, respondeu: true });
    await entrar();
    expect(tela.dia).toBeNull();
    expect(guardar).not.toHaveBeenCalled();
    wrapper.unmount();

    conta.value += 1;
    podePedirAvisos.mockReturnValue(false);
    servidor.mockResolvedValue({ situacao: 'em_dia', respondeu: true });
    await entrar();
    expect(tela.dia).toBeNull();
    expect(guardar).toHaveBeenCalledTimes(1);
  });
});
