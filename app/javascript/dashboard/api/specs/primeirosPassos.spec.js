import PrimeirosPassosAPI from '../primeirosPassos';

const semRede = () => Object.assign(new Error('rede'), { isAxiosError: true });
const PEDIDO = { status: 202, data: { poll_url: '/ai_requests/1' } };

describe('PrimeirosPassosAPI', () => {
  const axiosDeVerdade = window.axios;
  const axiosMock = { post: vi.fn(), get: vi.fn(), delete: vi.fn() };

  beforeEach(() => {
    vi.useFakeTimers();
    vi.resetAllMocks();
    window.axios = axiosMock;
  });
  afterEach(() => {
    vi.useRealTimers();
    window.axios = axiosDeVerdade;
  });

  it('a rede que cai enquanto o servidor trabalha não repete o pedido', async () => {
    axiosMock.post.mockResolvedValue(PEDIDO);
    axiosMock.get
      .mockRejectedValueOnce(semRede())
      .mockResolvedValue({ data: { status: 'done', result: { ok: 1 } } });

    const resposta = PrimeirosPassosAPI.pedir('corrigir', { pedido: 'x' });
    await vi.runAllTimersAsync();

    expect(await resposta).toEqual({ ok: 1 });
    expect(axiosMock.post).toHaveBeenCalledOnce();
  });

  it('a recusa da empresa insiste até a rede voltar', async () => {
    axiosMock.delete
      .mockRejectedValueOnce(semRede())
      .mockRejectedValueOnce(semRede())
      .mockRejectedValueOnce(semRede())
      .mockResolvedValue({});

    const resposta = PrimeirosPassosAPI.recusar();
    await vi.runAllTimersAsync();
    await resposta;

    expect(axiosMock.delete).toHaveBeenCalledTimes(4);
  });

  it('a chave vai no corpo, e a rede que cai não a perde', async () => {
    axiosMock.post
      .mockRejectedValueOnce(semRede())
      .mockResolvedValue({ data: { situacao: 'certa' } });

    const resposta = PrimeirosPassosAPI.chave('sk-dela');
    await vi.runAllTimersAsync();

    expect(await resposta).toBe('certa');
    const [url, corpo] = axiosMock.post.mock.calls.at(-1);
    expect(url).toContain('primeiros_passos/chave');
    expect(url).not.toContain('sk-dela');
    expect(corpo).toEqual({ api_key: 'sk-dela' });
  });

  it('o pedido que não chegou vai de novo com a mesma vez', async () => {
    axiosMock.post.mockRejectedValueOnce(semRede()).mockResolvedValue(PEDIDO);
    axiosMock.get.mockResolvedValue({ data: { status: 'done', result: {} } });

    const resposta = PrimeirosPassosAPI.pedir('empresa', { conta: 'Bolos' });
    await vi.runAllTimersAsync();
    await resposta;

    const [primeiro, segundo] = axiosMock.post.mock.calls.map(
      ([, corpo]) => corpo
    );
    expect(primeiro).toMatchObject({ etapa: 'empresa', conta: 'Bolos' });
    expect(segundo).toEqual(primeiro);
  });
});
