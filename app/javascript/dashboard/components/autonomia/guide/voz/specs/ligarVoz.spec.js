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
  let fluxo;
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
      fluxo,
      perguntar: vi.fn().mockResolvedValue('Pronto.'),
      conversaId: () => 7,
      aoMudar: vi.fn(),
      aoAcabar,
      ...extra,
    });

  beforeEach(() => {
    vi.useFakeTimers();
    faixa = alvo({ stop: vi.fn() });
    canal = alvo({ readyState: 'open', send: vi.fn() });
    nivel = 0;
    fluxo = { getTracks: () => [faixa], getAudioTracks: () => [faixa] };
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

  it('liga, dá sinal de vida e, ao encerrar, avisa o servidor uma vez', async () => {
    const voz = await ligar();
    expect(api.abrir).toHaveBeenCalledWith({ sdp: 'oferta', conversaId: 7 });

    await vi.advanceTimersByTimeAsync(15000);
    expect(api.viva).toHaveBeenCalledWith(3, 7);

    voz.encerrar();
    voz.encerrar();
    expect(api.encerrar).toHaveBeenCalledTimes(1);
    expect(aoAcabar.mock.calls).toEqual([[FIM.PESSOA]]);
  });

  it('ela foi a outro aplicativo e voltou: a tela continua acesa até o fim da conversa', async () => {
    const trava = { release: vi.fn().mockResolvedValue() };
    const request = vi.fn().mockResolvedValue(trava);
    vi.stubGlobal('navigator', { wakeLock: { request } });
    const voz = await ligar();
    expect(request).toHaveBeenCalledTimes(1);

    document.dispatchEvent(new Event('visibilitychange'));
    await vi.advanceTimersByTimeAsync(0);
    expect(request).toHaveBeenCalledTimes(2);

    voz.encerrar();
    expect(trava.release).toHaveBeenCalled();
    document.dispatchEvent(new Event('visibilitychange'));
    expect(request).toHaveBeenCalledTimes(2);
  });

  it('quando o servidor não abre, diz que caiu e deixa o microfone para a próxima tentativa', async () => {
    api.abrir.mockRejectedValue(new Error('503'));
    await expect(ligar()).rejects.toMatchObject({ fim: FIM.CAIU });
    expect(faixa.stop).not.toHaveBeenCalled();
  });

  it.each([
    ['o servidor respondeu que não abre', { response: { status: 503 } }, true],
    ['a internet falhou', new Error('Network Error'), false],
  ])('separa a recusa da queda: %s', async (_, erro, recusada) => {
    api.abrir.mockRejectedValue(erro);
    await expect(ligar()).rejects.toMatchObject({ recusada });
  });

  it.each(['RTCPeerConnection', 'AudioContext'])(
    'este navegador não faz a ligação (%s): é recusa, e não queda',
    async falta => {
      vi.stubGlobal(falta, undefined);
      await expect(ligar()).rejects.toMatchObject({ recusada: true });
      expect(api.abrir).not.toHaveBeenCalled();
    }
  );

  it.each([
    ['com internet, a voz não chega a esta rede', true],
    ['a internet caiu no meio', false],
  ])('o servidor abriu e a conversa não começa: %s', async (_, naRede) => {
    const olhar = vi.spyOn(navigator, 'onLine', 'get');
    olhar.mockReturnValue(naRede);
    conexao.setRemoteDescription = async () => {};
    const falha = expect(ligar()).rejects.toMatchObject({
      recusada: naRede,
    });
    await vi.advanceTimersByTimeAsync(12000);
    await falha;
    olhar.mockRestore();
  });

  it('desliga quando outra aba assume, e não quando só o sinal se perde', async () => {
    await ligar();
    api.viva.mockRejectedValueOnce(new Error('sem rede'));
    await vi.advanceTimersByTimeAsync(15000);
    api.viva.mockRejectedValueOnce({ response: { status: 502 } });
    await vi.advanceTimersByTimeAsync(15000);
    expect(aoAcabar).not.toHaveBeenCalled();

    api.viva.mockRejectedValueOnce({ response: { status: 404 } });
    await vi.advanceTimersByTimeAsync(15000);
    expect(aoAcabar).toHaveBeenCalledWith(FIM.OUTRA_ABA);
  });

  it('desliga quando a pessoa não está mais no painel', async () => {
    await ligar();
    api.viva.mockRejectedValueOnce({ response: { status: 401 } });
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

  it('o fone desligou no meio: cai, em vez de dizer que ouve', async () => {
    await ligar();
    faixa.emitir('ended');
    expect(aoAcabar.mock.calls).toEqual([[FIM.CAIU]]);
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

  it('encerrou enquanto a sessão abria: fecha a que chegou e não toca nada', async () => {
    let chegar;
    api.abrir.mockReturnValue(
      new Promise(ok => {
        chegar = () => ok({ id: 9, sdp: 'volta', batimento: 15 });
      })
    );
    const desistir = new AbortController();
    const ligando = ligar({ sinal: desistir.signal });
    await vi.advanceTimersByTimeAsync(0);
    desistir.abort();
    chegar();
    expect(await ligando).toBeNull();
    expect(api.encerrar).toHaveBeenCalledWith(9);
    expect(som.play).not.toHaveBeenCalled();
  });

  it('sem o som do outro lado, desiste no prazo', async () => {
    conexao.setRemoteDescription = async () =>
      evento({ type: 'session.started' });
    const ligando = expect(ligar()).rejects.toMatchObject({ fim: FIM.CAIU });
    await vi.advanceTimersByTimeAsync(12000);
    await ligando;
  });

  it('caiu no começo: larga na hora, para a próxima tentativa', async () => {
    conexao.setRemoteDescription = async () =>
      evento({ type: 'session.closed' });
    expect(await ligar()).toBeNull();
    expect(aoAcabar).toHaveBeenCalledWith(FIM.CAIU);
  });

  it('acabou com o volume abaixado: a próxima começa no volume normal, e o som de outra ligação fica', async () => {
    const voz = await ligar();
    ajustarVolume(som, 0.12);
    voz.encerrar();
    expect(som).toMatchObject({ volume: 1, srcObject: null });

    const antiga = await ligar();
    const daOutra = {};
    som.srcObject = daOutra;
    antiga.encerrar();
    expect(som.srcObject).toBe(daOutra);
  });
});
