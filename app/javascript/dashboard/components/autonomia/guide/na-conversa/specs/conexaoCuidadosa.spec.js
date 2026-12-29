import WahaInboxAPI from 'dashboard/api/wahaInbox';
import WahaMemberConnectionAPI from 'dashboard/api/wahaMemberConnection';
import { conexaoCuidadosa } from '../conexaoCuidadosa';

vi.mock('dashboard/api/wahaInbox', () => ({
  default: { connection: vi.fn(), reconnect: vi.fn(), requestCode: vi.fn() },
}));
vi.mock('dashboard/api/wahaMemberConnection', () => ({
  default: { connection: vi.fn(), reconnect: vi.fn(), requestCode: vi.fn() },
}));
vi.mock('dashboard/api/autonomia/inviteConnection', () => ({ default: {} }));

const pedidos = () =>
  WahaInboxAPI.reconnect.mock.calls.map(([, { onlyIfOut }]) => onlyIfOut);

// #4253 — pedir o código nunca derruba quem está conectado.
describe('conexaoCuidadosa', () => {
  beforeEach(() => {
    vi.useFakeTimers();
    vi.clearAllMocks();
    WahaInboxAPI.reconnect.mockResolvedValue({});
  });
  afterEach(() => vi.useRealTimers());

  it('vai pelo caminho da pessoa', async () => {
    WahaMemberConnectionAPI.reconnect.mockResolvedValue({});
    await conexaoCuidadosa('membro').reconnect(5);

    expect(WahaMemberConnectionAPI.reconnect).toHaveBeenCalled();
    expect(WahaInboxAPI.reconnect).not.toHaveBeenCalled();
  });

  it('só religa a caixa fora do ar enquanto o código chega', async () => {
    WahaInboxAPI.connection.mockResolvedValue({ data: { qr: 'x' } });
    const api = conexaoCuidadosa('gestor');
    await api.reconnect(5);
    await api.connection(5);
    await api.reconnect(5);

    expect(pedidos()).toEqual([true, true]);
  });

  it('religar teve tempo e não trouxe código: o seguinte começa do zero, só se ela ainda estiver fora', async () => {
    WahaInboxAPI.connection.mockResolvedValue({ data: { qr: null } });
    const api = conexaoCuidadosa('gestor');
    await api.reconnect(5);
    await api.connection(5);
    await api.reconnect(5);
    vi.advanceTimersByTime(15000);
    await api.reconnect(5);

    expect(pedidos()).toEqual([true, true, true]);
    expect(
      WahaInboxAPI.reconnect.mock.calls.map(([, { startOver }]) => startOver)
    ).toEqual([undefined, undefined, true]);
  });

  it('sem ver o estado da caixa, nunca começa do zero', async () => {
    const api = conexaoCuidadosa('gestor');
    await api.reconnect(5);
    vi.advanceTimersByTime(15000);
    await api.reconnect(5, { onlyIfOut: true });

    expect(WahaInboxAPI.reconnect).toHaveBeenLastCalledWith(5, {
      onlyIfOut: true,
    });
  });

  it('o celular errado leu: a pessoa pede outro código do zero', async () => {
    const api = conexaoCuidadosa('gestor');
    api.comecarDoZero();
    await api.reconnect(5);

    expect(pedidos()).toEqual([false]);
  });
});
