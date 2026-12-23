import { ajustarVolume, FIM, ligarVoz } from '../ligarVoz';

const alvo = extra => {
  const ouvintes = {};
  return {
    addEventListener: (nome, ouvir) => {
      ouvintes[nome] = [...(ouvintes[nome] || []), ouvir];
    },
    emitir: (nome, dado = {}) => (ouvintes[nome] || []).forEach(f => f(dado)),
    ...extra,
  };
};

describe('ligarVoz', () => {
  let faixa;
  let canal;
  let conexao;
  let api;
  let som;
  let aoAcabar;
  let nivel;

  const evento = dado =>
    canal.emitir('message', { data: JSON.stringify(dado) });
  const ligar = (extra = {}) =>
    ligarVoz({
      api,
      som,
      perguntar: vi.fn().mockResolvedValue('Pronto.'),
      conversaId: () => 7,
      aoMudar: vi.fn(),
      aoAcabar,
      ...extra,
    });

  beforeEach(() => {
    vi.useFakeTimers();
    faixa = { stop: vi.fn() };
    canal = alvo({ readyState: 'open', send: vi.fn() });
    nivel = 0;
    const fluxo = { getTracks: () => [faixa], getAudioTracks: () => [faixa] };
    conexao = alvo({
      iceGatheringState: 'complete',
      connectionState: 'connected',
      localDescription: { sdp: 'oferta' },
      addTrack: vi.fn(),
      close: vi.fn(),
      createDataChannel: () => canal,
      createOffer: async () => ({}),
      setLocalDescription: async () => {},
      setRemoteDescription: async () => {
        conexao.emitir('track', { streams: [{}] });
        evento({ type: 'session.started' });
      },
    });
    vi.stubGlobal('navigator', {
      mediaDevices: { getUserMedia: vi.fn().mockResolvedValue(fluxo) },
    });
    vi.stubGlobal('RTCPeerConnection', function Conexao() {
      return conexao;
    });
    vi.stubGlobal('AudioContext', function Contexto() {
      return {
        resume: vi.fn(),
        close: vi.fn(),
        createAnalyser: () => ({
          getFloatTimeDomainData: quadro => quadro.fill(nivel),
        }),
        createMediaStreamSource: () => ({ connect: vi.fn() }),
      };
    });
    som = { play: vi.fn().mockResolvedValue(), volume: 1, muted: false };
    aoAcabar = vi.fn();
    api = {
      abrir: vi.fn().mockResolvedValue({ id: 3, sdp: 'volta', batimento: 15 }),
      viva: vi.fn().mockResolvedValue(),
      encerrar: vi.fn().mockResolvedValue(),
    };
  });

  afterEach(() => {
    vi.useRealTimers();
    vi.unstubAllGlobals();
  });

  it('liga, dá sinal de vida e, ao encerrar, solta o microfone e avisa o servidor', async () => {
    const voz = await ligar();
    expect(api.abrir).toHaveBeenCalledWith({ sdp: 'oferta', conversaId: 7 });

    await vi.advanceTimersByTimeAsync(15000);
    expect(api.viva).toHaveBeenCalledWith(3, 7);

    voz.encerrar();
    voz.encerrar();
    expect(faixa.stop).toHaveBeenCalled();
    expect(api.encerrar).toHaveBeenCalledTimes(1);
    expect(aoAcabar.mock.calls).toEqual([[FIM.PESSOA]]);
  });

  it('sem microfone, diz o motivo e não abre sessão', async () => {
    navigator.mediaDevices.getUserMedia.mockRejectedValue(new Error('negado'));
    await expect(ligar()).rejects.toMatchObject({ fim: FIM.MICROFONE });
    expect(api.abrir).not.toHaveBeenCalled();
  });

  it('quando o servidor não abre, solta o microfone', async () => {
    api.abrir.mockRejectedValue(new Error('503'));
    await expect(ligar()).rejects.toMatchObject({ fim: FIM.CAIU });
    expect(faixa.stop).toHaveBeenCalled();
  });

  it('desliga quando outra aba assume, e não quando só o sinal se perde', async () => {
    await ligar();
    api.viva.mockRejectedValueOnce(new Error('sem rede'));
    await vi.advanceTimersByTimeAsync(15000);
    expect(aoAcabar).not.toHaveBeenCalled();

    api.viva.mockRejectedValueOnce({ response: { status: 404 } });
    await vi.advanceTimersByTimeAsync(15000);
    expect(aoAcabar).toHaveBeenCalledWith(FIM.OUTRA_ABA);
  });

  it('aguenta uma oscilação curta da rede e cai na longa', async () => {
    await ligar();
    conexao.connectionState = 'disconnected';
    conexao.emitir('connectionstatechange');
    await vi.advanceTimersByTimeAsync(3000);
    conexao.connectionState = 'connected';
    conexao.emitir('connectionstatechange');
    await vi.advanceTimersByTimeAsync(5000);
    expect(aoAcabar).not.toHaveBeenCalled();

    conexao.connectionState = 'disconnected';
    conexao.emitir('connectionstatechange');
    await vi.advanceTimersByTimeAsync(7000);
    expect(aoAcabar).toHaveBeenCalledWith(FIM.CAIU);
  });

  it('pausa depois de um minuto sem ninguém falar', async () => {
    await ligar();
    await vi.advanceTimersByTimeAsync(58000);
    expect(aoAcabar).not.toHaveBeenCalled();
    await vi.advanceTimersByTimeAsync(4000);
    expect(aoAcabar).toHaveBeenCalledWith(FIM.PAUSA);
  });

  it('abaixa o volume e, onde o volume não muda, cala', () => {
    ajustarVolume(som, 0.12);
    expect(som).toMatchObject({ volume: 0.12, muted: false });

    const doIphone = { muted: false };
    Object.defineProperty(doIphone, 'volume', { get: () => 1, set: () => {} });
    ajustarVolume(doIphone, 0.12);
    expect(doIphone.muted).toBe(true);
    ajustarVolume(doIphone, 1);
    expect(doIphone.muted).toBe(false);
  });
});
