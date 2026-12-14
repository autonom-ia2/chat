// #3890 — ouvir uma ligação ao vivo: o pedido, o som que cai e volta, e cada recusa com o seu caminho.
import { createPinia, setActivePinia } from 'pinia';
import CallsAPI from 'dashboard/api/calls';
import * as som from 'dashboard/composables/somDaEscuta';
import {
  AVISO_DE_ATENDER_MS,
  ESTADOS_DA_ESCUTA as E,
  TENTATIVAS,
  daLinha,
  estadoAoFechar,
  useEscutaStore,
} from '../escuta';

vi.mock('dashboard/api/calls', () => ({
  default: { agora: vi.fn(), escuta: vi.fn() },
}));
vi.mock('dashboard/composables/somDaEscuta', () => ({
  ouvir: vi.fn(),
  mudarVolume: vi.fn(),
  pararDeOuvir: vi.fn(),
  prepararSom: vi.fn(),
  retomarSom: vi.fn(),
  somPausado: vi.fn(() => false),
}));

const LINHA = daLinha({
  id: 7,
  conversation_display_id: 42,
  inbox_name: 'Vendas',
  started_at: 1_800_000_000,
  cliente: { nome: 'Ana Paula' },
  atende: { tipo: 'pessoa', user_id: 3, nome: 'Carla' },
  ouvintes: [{ user_id: 9, nome: 'Marina' }],
  ouvir: 'pode',
});

const recusa = (status, data) => ({ response: { status, data } });

describe('useEscutaStore (#3890)', () => {
  let escuta;

  beforeEach(() => {
    setActivePinia(createPinia());
    escuta = useEscutaStore();
    vi.clearAllMocks();
    vi.useFakeTimers();
    CallsAPI.escuta.mockResolvedValue({
      data: { audio_url: 'wss://motor/x', ouvinte: 'u1' },
    });
    som.ouvir.mockResolvedValue();
  });

  afterEach(() => vi.useRealTimers());

  it('lê a linha da faixa como o servidor manda', () => {
    expect(LINHA).toMatchObject({
      id: 7,
      conversationDisplayId: 42,
      caixa: 'Vendas',
      inicio: 1_800_000_000_000,
      emEsperaDesde: null,
      atende: { tipo: 'pessoa', nome: 'Carla', userId: 3 },
      ouvintes: [{ userId: 9, nome: 'Marina' }],
      ouvir: 'pode',
    });
  });

  it('pede a escuta, abre o som e fica ouvindo', async () => {
    await escuta.ouvir(LINHA);

    expect(CallsAPI.escuta).toHaveBeenCalledWith(7);
    expect(som.ouvir).toHaveBeenCalledWith('wss://motor/x', expect.any(Object));
    expect(escuta.estado).toBe(E.OUVINDO);
    expect(escuta.ouvindoId).toBe(7);
  });

  it('sem a chave: diz quem libera', async () => {
    CallsAPI.escuta.mockRejectedValue(
      recusa(403, { erro: 'sem_permissao', administradores: ['Rodrigo'] })
    );

    await escuta.ouvir(LINHA);

    expect(escuta.estado).toBe(E.SEM_PERMISSAO);
    expect(escuta.administradores).toEqual(['Rodrigo']);
  });

  it('a ligação que acabou (ou que a pessoa não vê mais) diz que acabou', async () => {
    CallsAPI.escuta.mockRejectedValue(recusa(409, { erro: 'ligacao_acabou' }));
    await escuta.ouvir(LINHA);
    expect(escuta.estado).toBe(E.ACABOU);

    CallsAPI.escuta.mockRejectedValue(recusa(404, {}));
    await escuta.ouvir(LINHA);
    expect(escuta.estado).toBe(E.ACABOU);
  });

  it('lotada ou sem recurso: o player diz por quê, e a faixa se atualiza', async () => {
    CallsAPI.agora.mockResolvedValue({ data: { ligacoes: [] } });
    CallsAPI.escuta.mockRejectedValue(recusa(409, { erro: 'lotada' }));

    await escuta.ouvir(LINHA);

    expect(escuta.estado).toBe(E.LOTADA);
    expect(escuta.aberto).toBe(true);
    expect(CallsAPI.agora).toHaveBeenCalled();

    CallsAPI.escuta.mockRejectedValue(recusa(422, { erro: 'sem_recurso' }));
    await escuta.ouvir(LINHA);
    expect(escuta.estado).toBe(E.SEM_RECURSO);
  });

  it('o som é preparado no toque, antes de pedir a escuta (o celular só toca assim)', async () => {
    let pediu = false;
    som.prepararSom.mockImplementation(() => {
      expect(pediu).toBe(false);
    });
    CallsAPI.escuta.mockImplementation(async () => {
      pediu = true;
      return { data: { audio_url: 'wss://motor/x' } };
    });

    await escuta.ouvir(LINHA);

    expect(som.prepararSom).toHaveBeenCalledTimes(1);
  });

  it('o motor recusa depois de abrir: lotada, ainda tocando e a ligação esquecida não tentam de novo', async () => {
    CallsAPI.agora.mockResolvedValue({ data: { ligacoes: [] } });
    const fechaCom = async (codigo, estado) => {
      await escuta.ouvir(LINHA);
      som.ouvir.mock.calls.at(-1)[1].aoFechar(codigo);
      expect(escuta.estado).toBe(estado);
    };
    await fechaCom(4429, E.LOTADA);
    await fechaCom(4413, E.NAO_ATENDIDA);
    await fechaCom(4404, E.ACABOU);
    await fechaCom(4401, E.SEM_RECURSO);
    expect(CallsAPI.escuta).toHaveBeenCalledTimes(4);
  });

  it('a primeira conexão que falha continua em "Conectando"; só o som que já tocou é "trazido de volta"', async () => {
    som.ouvir.mockRejectedValueOnce(
      Object.assign(new Error('x'), { code: 1006 })
    );

    const pedido = escuta.ouvir(LINHA);
    await Promise.resolve();
    await Promise.resolve();
    expect(escuta.estado).toBe(E.CONECTANDO);
    await vi.runAllTimersAsync();
    await pedido;
    expect(escuta.estado).toBe(E.OUVINDO);
  });

  it('com o player diminuído, o fim da ligação abre o player: a barra fina nunca diz "Ouvindo" à toa', async () => {
    CallsAPI.agora.mockResolvedValue({ data: { ligacoes: [] } });
    await escuta.ouvir(LINHA);
    escuta.diminuir();

    som.ouvir.mock.calls[0][1].aoFechar(1000);

    expect(escuta.aberto).toBe(true);
    expect(escuta.aoVivo).toBe(false);
  });

  it('um motor que abre e fecha sem mandar som não prende a tela num laço', async () => {
    await escuta.ouvir(LINHA);
    som.ouvir.mock.calls.at(-1)[1].aoFechar(1011);
    await vi.runAllTimersAsync();
    som.ouvir.mock.calls.at(-1)[1].aoFechar(1011);
    await vi.runAllTimersAsync();
    som.ouvir.mock.calls.at(-1)[1].aoFechar(1011);
    await vi.runAllTimersAsync();
    som.ouvir.mock.calls.at(-1)[1].aoFechar(1011);
    expect(escuta.estado).toBe(E.NAO_DEU);
  });

  it('o som que já abre pausado (celular) também pede o toque', async () => {
    som.somPausado.mockReturnValueOnce(true);
    await escuta.ouvir(LINHA);
    expect(escuta.pausado).toBe(true);
    expect(escuta.aberto).toBe(true);
  });

  it('o foco só se move com a ação da pessoa, não quando a ligação termina sozinha', async () => {
    CallsAPI.agora.mockResolvedValue({ data: { ligacoes: [] } });
    await escuta.ouvir(LINHA);
    const depoisDeOuvir = escuta.focar;
    escuta.diminuir();
    expect(escuta.focar).toBe(depoisDeOuvir + 1);

    som.ouvir.mock.calls[0][1].aoFechar(1000);
    expect(escuta.aberto).toBe(true);
    expect(escuta.focar).toBe(depoisDeOuvir + 1);
  });

  it('o aparelho pausou o som: o player abre e pede um toque', async () => {
    await escuta.ouvir(LINHA);
    escuta.diminuir();

    som.ouvir.mock.calls[0][1].aoPausar(true);
    expect(escuta.pausado).toBe(true);
    expect(escuta.aberto).toBe(true);

    escuta.retomar();
    expect(som.retomarSom).toHaveBeenCalled();
  });

  it('o som que cai volta sozinho; depois de 3 tentativas, "não voltou" com Ouvir de novo', async () => {
    await escuta.ouvir(LINHA);
    const { aoFechar } = som.ouvir.mock.calls[0][1];
    som.ouvir.mockRejectedValue(Object.assign(new Error('x'), { code: 1006 }));

    aoFechar(1006);
    expect(escuta.estado).toBe(E.RECONECTANDO);
    for (let i = 0; i < TENTATIVAS; i += 1)
      // eslint-disable-next-line no-await-in-loop
      await vi.runAllTimersAsync();

    expect(escuta.estado).toBe(E.NAO_DEU);
    expect(CallsAPI.escuta).toHaveBeenCalledTimes(1 + TENTATIVAS);

    som.ouvir.mockResolvedValue();
    await escuta.recomecar();
    expect(escuta.estado).toBe(E.OUVINDO);
  });

  it('o fim da ligação e a outra janela fecham o som com o motivo', () => {
    expect(estadoAoFechar(1000)).toBe(E.TERMINOU);
    expect(estadoAoFechar(4409)).toBe(E.OUTRA_JANELA);
    expect(estadoAoFechar(4429)).toBe(E.LOTADA);
    expect(estadoAoFechar(4413)).toBe(E.NAO_ATENDIDA);
    expect(estadoAoFechar(1006)).toBe(E.RECONECTANDO);
  });

  it('a ligação terminou: diz quanto durou', async () => {
    CallsAPI.agora.mockResolvedValue({ data: { ligacoes: [] } });
    vi.setSystemTime(1_800_000_125_000);
    await escuta.ouvir(LINHA);
    const { aoFechar } = som.ouvir.mock.calls[0][1];

    aoFechar(1000);

    expect(escuta.estado).toBe(E.TERMINOU);
    expect(escuta.duracao).toBe(125);
    expect(som.pararDeOuvir).toHaveBeenCalled();
  });

  it('a espera do status vira "na música de espera"', async () => {
    await escuta.ouvir(LINHA);
    const { aoStatus } = som.ouvir.mock.calls[0][1];

    aoStatus({ onHold: true, heldAt: 1_800_000_060 });
    expect(escuta.ligacao.emEsperaDesde).toBe(1_800_000_060_000);
    aoStatus({ onHold: false });
    expect(escuta.ligacao.emEsperaDesde).toBeNull();
  });

  it('chegou uma ligação: o player diminui; atendeu: a escuta para e o aviso some sozinho', async () => {
    await escuta.ouvir(LINHA);

    escuta.chegouLigacao();
    expect(escuta.aberto).toBe(false);

    escuta.atendeu();
    expect(escuta.ativo).toBe(false);
    expect(escuta.avisoDeAtender).toMatchObject({
      cliente: 'Ana Paula',
      atende: 'Carla',
    });
    vi.advanceTimersByTime(AVISO_DE_ATENDER_MS);
    expect(escuta.avisoDeAtender).toBeNull();
  });

  it('a lista de quem ouve muda na faixa sem pedir de novo', async () => {
    CallsAPI.agora.mockResolvedValue({
      data: {
        pode_ouvir: true,
        maximo: 3,
        ligacoes: [
          { id: 7, ouvintes: [], atende: {}, cliente: {}, ouvir: 'pode' },
        ],
      },
    });
    await escuta.carregarAgora();

    escuta.ouvintesMudaram({
      id: 7,
      ouvintes: [{ user_id: 2, nome: 'Pedro' }],
    });

    expect(escuta.agora.ligacoes[0].ouvintes).toEqual([
      { userId: 2, nome: 'Pedro' },
    ]);
    expect(escuta.agora.ligacoes[0].ouvir).toBe('pode');

    escuta.ouvintesMudaram({
      id: 7,
      ouvintes: [1, 2, 3].map(n => ({ user_id: n, nome: `P${n}` })),
    });
    expect(escuta.agora.ligacoes[0].ouvir).toBe('lotada');
    expect(escuta.agora.podeOuvir).toBe(true);
  });

  it('a resposta atrasada de um pedido antigo não reabre o som que a pessoa já trocou', async () => {
    let soltar;
    CallsAPI.escuta.mockReturnValueOnce(
      new Promise(resolve => {
        soltar = resolve;
      })
    );
    const primeira = escuta.ouvir(LINHA);
    escuta.parar();
    await escuta.ouvir({ ...LINHA, id: 8 });
    expect(som.ouvir).toHaveBeenCalledTimes(1);

    soltar({ data: { audio_url: 'wss://motor/velho' } });
    await primeira;

    expect(som.ouvir).toHaveBeenCalledTimes(1);
    expect(som.ouvir).not.toHaveBeenCalledWith(
      'wss://motor/velho',
      expect.anything()
    );
    expect(escuta.ligacao.id).toBe(8);
  });

  it('o aviso do socket de uma escuta antiga não mexe na nova', async () => {
    CallsAPI.agora.mockResolvedValue({ data: { ligacoes: [] } });
    await escuta.ouvir(LINHA);
    const antigo = som.ouvir.mock.calls[0][1];
    await escuta.recomecar();

    antigo.aoFechar(1000);
    antigo.aoStatus({ onHold: true, heldAt: 1 });

    expect(escuta.estado).toBe(E.OUVINDO);
    expect(escuta.ligacao.emEsperaDesde).toBeNull();
  });

  it('a chave tirada da função no meio da escuta para o som e diz quem libera', async () => {
    await escuta.ouvir(LINHA);
    CallsAPI.agora.mockResolvedValue({
      data: { pode_ouvir: false, ligacoes: [] },
    });

    await escuta.carregarAgora();

    expect(escuta.estado).toBe(E.SEM_PERMISSAO);
    expect(som.pararDeOuvir).toHaveBeenCalled();
  });

  it('quem atende muda numa passagem: o player acompanha a faixa', async () => {
    await escuta.ouvir(LINHA);
    CallsAPI.agora.mockResolvedValue({
      data: {
        pode_ouvir: true,
        ligacoes: [
          {
            id: 7,
            atende: { tipo: 'pessoa', user_id: 4, nome: 'Bruno' },
            cliente: {},
            ouvir: 'pode',
          },
        ],
      },
    });

    await escuta.carregarAgora();

    expect(escuta.ligacao.atende).toMatchObject({ nome: 'Bruno', userId: 4 });
    expect(escuta.estado).toBe(E.OUVINDO);
  });

  it('a faixa que falhou no primeiro pedido continua sem resposta, para a página tentar de novo', async () => {
    CallsAPI.agora.mockRejectedValueOnce(new Error('503'));
    await escuta.carregarAgora();
    expect(escuta.agora).toMatchObject({ carregou: true, respondeu: false });

    CallsAPI.agora.mockResolvedValueOnce({
      data: { pode_ouvir: true, ligacoes: [] },
    });
    await escuta.carregarAgora();
    expect(escuta.agora).toMatchObject({ respondeu: true, podeOuvir: true });
  });

  it('só a resposta do último pedido da faixa vale', async () => {
    let soltar;
    CallsAPI.agora.mockReturnValueOnce(
      new Promise(resolve => {
        soltar = resolve;
      })
    );
    const velho = escuta.carregarAgora();
    CallsAPI.agora.mockResolvedValueOnce({
      data: { pode_ouvir: true, ligacoes: [{ id: 9, ouvir: 'pode' }] },
    });
    await escuta.carregarAgora();

    soltar({ data: { pode_ouvir: true, ligacoes: [] } });
    await velho;

    expect(escuta.agora.ligacoes.map(l => l.id)).toEqual([9]);
  });
});
