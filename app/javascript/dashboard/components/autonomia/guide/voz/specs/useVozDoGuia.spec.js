import { flushPromises } from '@vue/test-utils';

const ligarVoz = vi.fn();
const pedirMicrofone = vi.fn();
const falarGravada = vi.fn();
vi.mock('../ligarVoz', async original => ({
  ...(await original()),
  ligarVoz: (...args) => ligarVoz(...args),
  pedirMicrofone: () => pedirMicrofone(),
}));
vi.mock('../falaGravada', () => ({
  FALAS: { OI: 'oi', PERMITIR: 'permitir', VOLTEI: 'voltei' },
  falarGravada: (...args) => falarGravada(...args),
  calarGravada: vi.fn(),
}));

describe('useVozDoGuia', () => {
  let voz;
  let sessao;
  let opcoes;
  let faixa;
  let motor;
  let permissao;
  let tela;

  const internet = ligada => {
    vi.spyOn(navigator, 'onLine', 'get').mockReturnValue(ligada);
    window.dispatchEvent(new Event(ligada ? 'online' : 'offline'));
  };

  beforeEach(async () => {
    vi.useFakeTimers();
    vi.resetModules();
    permissao = 'granted';
    tela = 'três cards';
    vi.stubGlobal('Audio', function Som() {});
    Object.defineProperty(navigator, 'permissions', {
      configurable: true,
      value: { query: async () => ({ state: permissao }) },
    });
    faixa = { stop: vi.fn(), enabled: true };
    pedirMicrofone.mockReset().mockResolvedValue({
      getTracks: () => [faixa],
      getAudioTracks: () => [faixa],
    });
    falarGravada.mockReset().mockResolvedValue();
    sessao = { escrever: vi.fn(), contar: vi.fn(), encerrar: vi.fn() };
    ligarVoz.mockReset().mockImplementation(async recebidas => {
      opcoes = recebidas;
      return sessao;
    });
    motor = {
      perguntar: vi.fn().mockResolvedValue('Pronto.'),
      lugar: () => ({ tela }),
      conversaId: () => 7,
      idioma: () => 'pt_BR',
      abrirPainel: vi.fn(),
      fecharPainel: vi.fn(),
    };
    voz = (await import('../useVozDoGuia')).useVozDoGuia();
    voz.ligarMotor(motor);
  });

  afterEach(() => {
    voz.desligar();
    vi.useRealTimers();
    vi.restoreAllMocks();
    vi.unstubAllGlobals();
  });

  it('um toque: sai do painel, cumprimenta na hora e liga', async () => {
    voz.conversar();
    await flushPromises();
    expect(motor.fecharPainel).toHaveBeenCalled();
    expect(falarGravada).toHaveBeenCalledWith('oi', 'pt_BR');
    expect(voz.estado.situacao).toBe('ligada');
  });

  it('com o navegador perguntando, pede o toque em Permitir e só depois cumprimenta', async () => {
    permissao = 'prompt';
    let permitir;
    const fluxo = await pedirMicrofone();
    pedirMicrofone.mockReturnValue(
      new Promise(ok => {
        permitir = () => ok(fluxo);
      })
    );
    voz.conversar();
    await vi.advanceTimersByTimeAsync(500);
    expect(voz.estado.situacao).toBe('permitir');
    expect(falarGravada.mock.calls.map(([fala]) => fala)).toEqual(['permitir']);

    permitir();
    await flushPromises();
    expect(falarGravada).toHaveBeenLastCalledWith('oi', 'pt_BR');
    expect(voz.estado.situacao).toBe('ligada');
  });

  it('sem microfone, volta ao painel; na segunda recusa, mostra os passos', async () => {
    pedirMicrofone.mockRejectedValue(new Error('negado'));
    voz.conversar();
    await flushPromises();
    expect(voz.estado).toMatchObject({
      situacao: 'desligada',
      microfone: 'desligado',
    });
    expect(motor.abrirPainel).toHaveBeenCalled();
    expect(ligarVoz).not.toHaveBeenCalled();

    voz.conversar();
    await flushPromises();
    expect(voz.estado.microfone).toBe('passos');
  });

  it('encerrar durante a permissão solta o microfone que chegou depois', async () => {
    permissao = 'prompt';
    let permitir;
    const fluxo = await pedirMicrofone();
    pedirMicrofone.mockReturnValue(
      new Promise(ok => {
        permitir = () => ok(fluxo);
      })
    );
    voz.conversar();
    await vi.advanceTimersByTimeAsync(500);
    voz.encerrar();
    permitir();
    await flushPromises();
    expect(faixa.stop).toHaveBeenCalled();
    expect(ligarVoz).not.toHaveBeenCalled();
    expect(voz.estado.situacao).toBe('desligada');
  });

  it('o fone desligou: volta com o microfone que o aparelho tem agora', async () => {
    voz.conversar();
    await flushPromises();
    const doAparelho = { stop: vi.fn(), enabled: true };
    const novo = {
      getTracks: () => [doAparelho],
      getAudioTracks: () => [doAparelho],
    };
    pedirMicrofone.mockResolvedValue(novo);
    faixa.readyState = 'ended';
    opcoes.aoAcabar('caiu');
    await vi.advanceTimersByTimeAsync(1000);
    expect(pedirMicrofone).toHaveBeenCalledTimes(2);
    expect(opcoes.fluxo).toBe(novo);
    expect(voz.estado.situacao).toBe('ligada');
  });

  describe('o fone desligou e ela não esperou', () => {
    let abrir;
    let doAparelho;

    beforeEach(async () => {
      voz.conversar();
      await flushPromises();
      doAparelho = { stop: vi.fn(), enabled: true };
      pedirMicrofone.mockReturnValue(
        new Promise(ok => {
          abrir = () =>
            ok({
              getTracks: () => [doAparelho],
              getAudioTracks: () => [doAparelho],
            });
        })
      );
      faixa.readyState = 'ended';
      opcoes.aoAcabar('caiu');
      await vi.advanceTimersByTimeAsync(1000);
    });

    it('encerrou enquanto o microfone novo abria: ele não fica ligado', async () => {
      voz.encerrar();
      abrir();
      await flushPromises();
      expect(doAparelho.stop).toHaveBeenCalled();
      expect(ligarVoz).toHaveBeenCalledTimes(1);
    });

    it('entrou na senha enquanto a voz voltava: o microfone já chega mudo', async () => {
      voz.entrouNoSegredo('senha');
      const ouvia = [];
      ligarVoz.mockImplementation(async recebidas => {
        ouvia.push(recebidas.fluxo.getAudioTracks()[0].enabled);
        return sessao;
      });
      abrir();
      await flushPromises();
      expect(ouvia).toEqual([false]);
      expect(doAparelho.enabled).toBe(false);
      expect(voz.estado.situacao).toBe('segredo');
    });
  });

  it('caiu antes de terminar de abrir, e a abertura demorou: ainda assim volta', async () => {
    let desistir;
    ligarVoz.mockImplementationOnce(recebidas => {
      opcoes = recebidas;
      return new Promise(ok => {
        desistir = () => ok(null);
      });
    });
    voz.conversar();
    await flushPromises();
    opcoes.aoAcabar('caiu');
    await vi.advanceTimersByTimeAsync(5000);
    expect(ligarVoz).toHaveBeenCalledTimes(1);
    desistir();
    await vi.advanceTimersByTimeAsync(5000);
    expect(ligarVoz).toHaveBeenCalledTimes(2);
    expect(voz.estado.situacao).toBe('ligada');
  });

  it('o que não deu com a voz caída fica escrito até ela voltar, e aí ela conta', async () => {
    voz.conversar();
    await flushPromises();
    ligarVoz.mockRejectedValueOnce(new Error('caiu'));
    opcoes.aoAcabar('caiu');
    voz.contar('Não deu: pergunte.', 'Quer que eu tente de novo?');
    await vi.advanceTimersByTimeAsync(1000);
    expect(voz.estado.situacao).toBe('caiu');
    expect(voz.estado.frase).toBe('Quer que eu tente de novo?');

    falarGravada.mockClear();
    await vi.advanceTimersByTimeAsync(10000);
    expect(voz.estado.situacao).toBe('ligada');
    expect(sessao.contar).toHaveBeenLastCalledWith('Não deu: pergunte.');
    // A voz gravada não fala por cima da pergunta.
    expect(falarGravada).not.toHaveBeenCalled();
  });

  it('a voz voltou no meio da senha: ela conta o que ficou quando a senha acaba', async () => {
    voz.conversar();
    await flushPromises();
    opcoes.aoAcabar('caiu');
    voz.contar('Não deu: pergunte.', 'Quer que eu tente de novo?');
    voz.entrouNoSegredo('senha');
    await vi.advanceTimersByTimeAsync(1000);
    expect(voz.estado.situacao).toBe('segredo');
    expect(faixa.enabled).toBe(false);
    expect(sessao.contar).not.toHaveBeenCalledWith('Não deu: pergunte.');

    voz.saiuDoSegredo();
    expect(voz.estado.situacao).toBe('ligada');
    expect(sessao.contar).toHaveBeenLastCalledWith('Não deu: pergunte.');
  });

  it('caiu: volta sozinha, com o mesmo microfone, e avisa que voltou', async () => {
    voz.conversar();
    await flushPromises();
    opcoes.aoAcabar('caiu');
    expect(voz.estado).toMatchObject({ situacao: 'caiu', escrevendo: true });

    await vi.advanceTimersByTimeAsync(1000);
    expect(voz.estado.situacao).toBe('ligada');
    expect(voz.estado.fala).toBe('voltei');
    expect(falarGravada).toHaveBeenLastCalledWith('voltei', 'pt_BR');
    expect(pedirMicrofone).toHaveBeenCalledTimes(1);
  });

  it('enquanto a voz está caída, o microfone não ouve; na volta, ouve', async () => {
    voz.conversar();
    await flushPromises();
    internet(false);
    opcoes.aoAcabar('caiu');
    await vi.advanceTimersByTimeAsync(60000);
    expect(faixa.enabled).toBe(false);
    voz.entrouNoSegredo('senha');
    voz.saiuDoSegredo();
    expect(faixa.enabled).toBe(false);

    let voltar;
    ligarVoz.mockReturnValueOnce(
      new Promise(pronta => {
        voltar = () => pronta(sessao);
      })
    );
    internet(true);
    await vi.advanceTimersByTimeAsync(1000);
    expect(ligarVoz).toHaveBeenCalledTimes(2);
    voz.entrouNoSegredo('senha');
    voz.saiuDoSegredo();
    expect(faixa.enabled).toBe(false);
    voltar();
    await flushPromises();
    expect(voz.estado.situacao).toBe('ligada');
    expect(faixa.enabled).toBe(true);
    expect(pedirMicrofone).toHaveBeenCalledTimes(1);
  });

  it('continua tentando enquanto a voz não volta', async () => {
    ligarVoz.mockRejectedValue(new Error('caiu'));
    voz.conversar();
    await flushPromises();
    await vi.advanceTimersByTimeAsync(1000 + 2000 + 4000);
    expect(ligarVoz).toHaveBeenCalledTimes(4);
    expect(voz.estado.situacao).toBe('caiu');
  });

  describe('o servidor recusa a voz', () => {
    const recusa = Object.assign(new Error('caiu'), { recusada: true });

    it('três vezes seguidas: para de tentar, solta o microfone e segue no Guia escrito', async () => {
      ligarVoz.mockRejectedValue(recusa);
      voz.conversar();
      await flushPromises();
      await vi.advanceTimersByTimeAsync(1000);
      expect(voz.estado.situacao).toBe('caiu');
      expect(motor.abrirPainel).not.toHaveBeenCalled();
      await vi.advanceTimersByTimeAsync(2000);
      expect(voz.estado).toMatchObject({
        situacao: 'desligada',
        microfone: 'sem_voz',
        recusas: 1,
      });
      expect(faixa.stop).toHaveBeenCalled();
      expect(motor.abrirPainel).toHaveBeenCalledTimes(1);
      await vi.advanceTimersByTimeAsync(60000);
      expect(ligarVoz).toHaveBeenCalledTimes(3);

      // Tocar em Conversar tenta de verdade, e o microfone negado agora é outro assunto.
      pedirMicrofone.mockRejectedValue(new Error('negado'));
      voz.conversar();
      await flushPromises();
      expect(voz.estado.microfone).toBe('desligado');
    });

    it('a conexão cai sempre antes de começar: também segue no Guia escrito', async () => {
      ligarVoz.mockImplementation(async ({ aoAcabar }) => {
        aoAcabar('caiu');
        return null;
      });
      voz.conversar();
      await flushPromises();
      await vi.advanceTimersByTimeAsync(1000 + 2000 + 4000);
      expect(voz.estado).toMatchObject({
        situacao: 'desligada',
        microfone: 'sem_voz',
      });
      const vezes = ligarVoz.mock.calls.length;
      await vi.advanceTimersByTimeAsync(60000);
      expect(ligarVoz).toHaveBeenCalledTimes(vezes);
    });

    it('quem já conversava espera meio minuto: o servidor pode só estar trocando de versão', async () => {
      voz.conversar();
      await flushPromises();
      ligarVoz.mockRejectedValue(recusa);
      opcoes.aoAcabar('caiu');
      await vi.advanceTimersByTimeAsync(1000 + 2000 + 4000 + 8000 + 15000);
      expect(voz.estado.situacao).toBe('caiu');
      await vi.advanceTimersByTimeAsync(30000);
      expect(voz.estado).toMatchObject({
        situacao: 'desligada',
        microfone: 'sem_voz',
      });
    });

    it.each([
      ['na tela', '<textarea></textarea>', campo => campo.focus()],
      [
        'na barra, e já saiu do campo',
        '<div data-barra-da-voz><input /></div>',
        campo => {
          campo.value = 'Muda a campanha para';
        },
      ],
    ])(
      'ela está escrevendo %s: o Guia só abre quando ela termina',
      async (_, html, escreve) => {
        document.body.innerHTML = html;
        escreve(document.querySelector('textarea, input'));
        ligarVoz.mockRejectedValue(recusa);
        voz.conversar();
        await flushPromises();
        await vi.advanceTimersByTimeAsync(1000 + 2000);
        expect(ligarVoz).toHaveBeenCalledTimes(3);
        expect(voz.estado.situacao).toBe('caiu');
        expect(motor.abrirPainel).not.toHaveBeenCalled();
        document.body.innerHTML = '';
        await vi.advanceTimersByTimeAsync(4000);
        expect(voz.estado.microfone).toBe('sem_voz');
        expect(motor.abrirPainel).toHaveBeenCalledTimes(1);
      }
    );

    it('o campo da barra ficou vazio com o cursor: ela já mandou, e o Guia abre', async () => {
      document.body.innerHTML = '<div data-barra-da-voz><input /></div>';
      document.querySelector('input').focus();
      ligarVoz.mockRejectedValue(recusa);
      voz.conversar();
      await flushPromises();
      await vi.advanceTimersByTimeAsync(1000 + 2000);
      expect(voz.estado.microfone).toBe('sem_voz');
      expect(motor.abrirPainel).toHaveBeenCalledTimes(1);
      document.body.innerHTML = '';
    });

    it('um tropeço no meio não conta: a voz volta', async () => {
      ligarVoz
        .mockRejectedValueOnce(recusa)
        .mockRejectedValueOnce(recusa)
        .mockRejectedValueOnce(new Error('caiu'))
        .mockRejectedValueOnce(recusa);
      voz.conversar();
      await flushPromises();
      await vi.advanceTimersByTimeAsync(1000 + 2000 + 4000 + 8000);
      expect(voz.estado.situacao).toBe('ligada');
      expect(motor.abrirPainel).not.toHaveBeenCalled();
    });
  });

  it('enquanto a voz não volta, o que ela escreve é feito e respondido na barra', async () => {
    ligarVoz.mockRejectedValue(new Error('caiu'));
    voz.conversar();
    await flushPromises();
    await voz.escrever('Cria um funil');
    expect(motor.perguntar.mock.calls[0][0]).toBe('Cria um funil');
    expect(voz.estado).toMatchObject({ quem: 'guia', frase: 'Pronto.' });
  });

  it('uma volta que falha não apaga a pergunta nem a resposta, e a voz conta quando volta', async () => {
    let responder;
    motor.perguntar.mockReturnValue(
      new Promise(ok => {
        responder = ok;
      })
    );
    voz.conversar();
    await flushPromises();
    ligarVoz.mockRejectedValue(new Error('caiu'));
    opcoes.aoAcabar('caiu');
    voz.escrever('Cria um funil');
    await vi.advanceTimersByTimeAsync(1000 + 2000);
    expect(voz.estado).toMatchObject({
      quem: 'pessoa',
      frase: 'Cria um funil',
    });

    responder('Criei o funil.');
    await flushPromises();
    await vi.advanceTimersByTimeAsync(4000 + 8000);
    expect(voz.estado).toMatchObject({
      situacao: 'caiu',
      quem: 'guia',
      frase: 'Criei o funil.',
    });

    falarGravada.mockClear();
    ligarVoz.mockImplementation(async recebidas => {
      opcoes = recebidas;
      return sessao;
    });
    await vi.advanceTimersByTimeAsync(60000);
    expect(voz.estado.situacao).toBe('ligada');
    expect(sessao.contar.mock.calls.at(-1)[0]).toContain('Criei o funil.');
    expect(falarGravada).not.toHaveBeenCalled();
  });

  it('sem internet guarda o que ela escreveu e manda uma vez quando a rede volta', async () => {
    voz.conversar();
    await flushPromises();
    opcoes.aoAcabar('caiu');
    internet(false);
    await voz.escrever('Cria um funil');
    await vi.advanceTimersByTimeAsync(60000);
    expect(voz.estado).toMatchObject({ semRede: true, guardou: true });
    expect(motor.perguntar).not.toHaveBeenCalled();
    expect(ligarVoz).toHaveBeenCalledTimes(1);

    internet(true);
    await flushPromises();
    expect(motor.perguntar.mock.calls.map(([pedido]) => pedido)).toEqual([
      'Cria um funil',
    ]);
    expect(voz.estado).toMatchObject({ situacao: 'ligada', guardou: false });
  });

  it.each([['com a voz caída'], ['com a voz ligada']])(
    'o pedido guardado %s leva a tela em que ela pediu, e não a de agora',
    async quando => {
      voz.conversar();
      await flushPromises();
      internet(false);
      voz.escrever('Mova esses');
      if (quando === 'com a voz caída') opcoes.aoAcabar('caiu');
      tela = 'outros cards';
      sessao.escrever.mockImplementation((pedido, lugar) =>
        opcoes.perguntar(pedido, undefined, lugar)
      );
      internet(true);
      await flushPromises();
      const [pedido, , , lugar] = motor.perguntar.mock.calls[0];
      expect([pedido, lugar]).toEqual(['Mova esses', { tela: 'três cards' }]);
    }
  );

  it('o pedido que não chegou volta com a tela da primeira vez', async () => {
    voz.conversar();
    await flushPromises();
    internet(false);
    motor.perguntar.mockRejectedValueOnce(
      Object.assign(new Error(''), { antes: {} })
    );
    await opcoes.perguntar('Mova esses').catch(() => {});
    tela = 'outros cards';
    opcoes.aoAcabar('caiu');
    internet(true);
    await flushPromises();
    expect(motor.perguntar.mock.calls[1][3]).toEqual({ tela: 'três cards' });
  });

  it('a internet já tinha voltado quando a ida caiu: o pedido vai de novo na hora, e a voz não diz que falhou', async () => {
    voz.conversar();
    await flushPromises();
    // A fila está ocupada com o trabalho que ela quer parar.
    internet(false);
    await voz.escrever('Cria um funil');
    sessao.escrever.mockReturnValue(new Promise(() => {}));
    internet(true);
    await flushPromises();

    const antes = { mensagem: 1 };
    motor.perguntar
      .mockRejectedValueOnce(Object.assign(new Error('Não deu.'), { antes }))
      .mockResolvedValueOnce('Parei.');
    await expect(opcoes.perguntar('Para')).resolves.toBe('Parei.');
    expect(motor.perguntar.mock.lastCall.slice(3)).toEqual([
      { tela: 'três cards' },
      antes,
    ]);
    expect(sessao.contar).not.toHaveBeenCalled();
    expect(voz.estado.guardou).toBe(false);
  });

  it('o pedido feito antes da queda é contado quando a voz já voltou', async () => {
    let responder;
    motor.perguntar.mockReturnValue(
      new Promise(ok => {
        responder = ok;
      })
    );
    voz.conversar();
    await flushPromises();
    opcoes.perguntar('Cria um funil');
    opcoes.aoAcabar('caiu');
    await vi.advanceTimersByTimeAsync(1000);
    responder('Criei o funil.');
    await flushPromises();
    expect(sessao.contar.mock.calls[0][0]).toContain('Criei o funil.');
  });

  it('num campo de senha o microfone se cala, e volta quando ela quer', async () => {
    voz.conversar();
    await flushPromises();
    voz.entrouNoSegredo('chave');
    expect(faixa.enabled).toBe(false);
    expect(voz.estado.situacao).toBe('segredo');

    voz.contar('A chave não funcionou.');
    expect(sessao.contar).toHaveBeenLastCalledWith('A chave não funcionou.');

    voz.voltarAFalar();
    expect(faixa.enabled).toBe(true);
    expect(voz.estado.situacao).toBe('ligada');
  });

  it('se a voz cai durante a senha, o microfone segue calado até ela voltar a falar', async () => {
    voz.conversar();
    await flushPromises();
    voz.entrouNoSegredo('chave');
    opcoes.aoAcabar('caiu');
    await vi.advanceTimersByTimeAsync(60000);
    expect(voz.estado.situacao).toBe('segredo');
    expect(ligarVoz).toHaveBeenCalledTimes(1);
    expect(faixa.enabled).toBe(false);
  });

  it('em pausa solta o microfone, e um toque recomeça', async () => {
    voz.conversar();
    await flushPromises();
    opcoes.aoAcabar('pausa');
    expect(voz.estado.situacao).toBe('pausa');
    expect(faixa.stop).toHaveBeenCalled();

    voz.voltarAFalar();
    await flushPromises();
    expect(voz.estado.situacao).toBe('ligada');
  });

  it('atendeu uma ligação: o Guia para de ouvir, e a resposta que vinha fica escrita', async () => {
    let responder;
    motor.perguntar.mockReturnValue(
      new Promise(resolve => {
        responder = resolve;
      })
    );
    voz.conversar();
    await flushPromises();
    opcoes.perguntar('Quantas conversas abertas?', vi.fn());
    voz.mudouALigacao(true);
    expect(voz.estado.situacao).toBe('pausa');
    expect(sessao.encerrar).toHaveBeenCalled();
    expect(faixa.stop).toHaveBeenCalled();

    responder('São 12.');
    await flushPromises();
    expect(voz.estado.frase).toBe('São 12.');
    // O que ela tocou na tela durante a pausa também aparece, e a voz conta quando volta.
    voz.contar('Conte que foi.', 'Mandada.');
    expect(voz.estado.frase).toBe('Mandada.');
    expect(sessao.contar).not.toHaveBeenCalled();
    // Outra ligação em seguida não apaga nada.
    voz.mudouALigacao(true);
    expect(voz.estado.frase).toBe('Mandada.');
    voz.mudouALigacao(false);
    voz.voltarAFalar();
    await flushPromises();
    expect(voz.estado.situacao).toBe('ligada');
    expect(sessao.contar).toHaveBeenCalledTimes(1);
    const [contado] = sessao.contar.mock.calls[0];
    expect(contado).toContain('São 12.');
    expect(contado).toContain('Conte que foi.');
  });

  it('voltou a falar antes de a resposta chegar: a voz conta quando ela chega', async () => {
    let responder;
    motor.perguntar.mockReturnValue(
      new Promise(resolve => {
        responder = resolve;
      })
    );
    voz.conversar();
    await flushPromises();
    opcoes.perguntar('Quantas conversas abertas?', vi.fn());
    voz.mudouALigacao(true);
    voz.mudouALigacao(false);
    voz.voltarAFalar();
    await flushPromises();
    responder('São 12.');
    await flushPromises();
    expect(sessao.contar).toHaveBeenCalledTimes(1);
    expect(sessao.contar.mock.calls[0][0]).toContain('São 12.');
  });

  it('dois pedidos guardados sem internet vão durante a ligação: a voz conta os dois', async () => {
    motor.perguntar
      .mockResolvedValueOnce('São 12.')
      .mockResolvedValueOnce('A Rita respondeu.');
    voz.conversar();
    await flushPromises();
    internet(false);
    voz.escrever('Quantas conversas abertas?');
    voz.escrever('E a Rita?');
    voz.mudouALigacao(true);
    internet(true);
    await flushPromises();
    voz.mudouALigacao(false);
    voz.voltarAFalar();
    await flushPromises();
    const [contado] = sessao.contar.mock.calls[0];
    expect(contado).toContain('São 12.');
    expect(contado).toContain('A Rita respondeu.');
  });

  it('a rede volta com dois pedidos: a voz que ligou no meio conta também o segundo', async () => {
    const respostas = [];
    motor.perguntar.mockImplementation(
      () =>
        new Promise(resolve => {
          respostas.push(resolve);
        })
    );
    voz.conversar();
    await flushPromises();
    internet(false);
    voz.escrever('Quantas conversas abertas?');
    voz.escrever('E a Rita?');
    let conectar;
    ligarVoz.mockReturnValue(
      new Promise(resolve => {
        conectar = resolve;
      })
    );
    opcoes.aoAcabar('caiu');
    internet(true);
    await flushPromises();
    respostas[0]('São 12.');
    await flushPromises();
    conectar(sessao);
    await flushPromises();
    respostas[1]('A Rita respondeu.');
    await flushPromises();
    const contado = sessao.contar.mock.calls.flat().join(' ');
    expect(contado.split('São 12.')).toHaveLength(2);
    expect(contado.split('A Rita respondeu.')).toHaveLength(2);
  });

  it('a resposta que chega depois de encerrar não é contada na conversa seguinte', async () => {
    voz.conversar();
    await flushPromises();
    internet(false);
    voz.escrever('Quantas conversas abertas?');
    voz.encerrar();
    await vi.advanceTimersByTimeAsync(10000);
    internet(true);
    await flushPromises();
    expect(motor.perguntar).toHaveBeenCalledTimes(1);
    voz.conversar();
    await flushPromises();
    expect(sessao.contar).not.toHaveBeenCalled();
  });

  it('a resposta comprida que chega em pausa é contada pelo começo, e não troca a tela', async () => {
    let responder;
    motor.perguntar.mockReturnValue(
      new Promise(resolve => {
        responder = resolve;
      })
    );
    voz.conversar();
    await flushPromises();
    opcoes.perguntar('Quais conversas estão abertas?', vi.fn());
    const podeLevar = motor.perguntar.mock.calls[0][2];
    expect(podeLevar()).toBe(true);
    voz.mudouALigacao(true);
    expect(podeLevar()).toBe(false);
    responder('Conversa aberta. '.repeat(200));
    await flushPromises();
    voz.mudouALigacao(false);
    voz.voltarAFalar();
    await flushPromises();
    expect(sessao.contar.mock.calls[0][0].length).toBeLessThan(1100);
  });

  it('numa ligação, a voz não começa', async () => {
    voz.mudouALigacao(true);
    voz.conversar();
    await flushPromises();
    expect(voz.estado.situacao).toBe('desligada');
    expect(pedirMicrofone).not.toHaveBeenCalled();
  });

  it('atendeu enquanto a voz ainda ligava: o microfone não abre depois', async () => {
    let abrir;
    pedirMicrofone.mockReturnValue(
      new Promise(resolve => {
        abrir = resolve;
      })
    );
    voz.conversar();
    await flushPromises();
    voz.mudouALigacao(true);
    abrir({ getTracks: () => [faixa], getAudioTracks: () => [faixa] });
    await flushPromises();
    expect(faixa.stop).toHaveBeenCalled();
    expect(ligarVoz).not.toHaveBeenCalled();
    expect(voz.estado.situacao).toBe('pausa');
  });

  it('sem conversa por voz, a ligação não muda nada', () => {
    voz.mudouALigacao(true);
    expect(voz.estado.situacao).toBe('desligada');
  });

  it('outra aba assumiu: a barra sai daqui', async () => {
    voz.conversar();
    await flushPromises();
    opcoes.aoAcabar('outra_aba');
    expect(voz.estado.situacao).toBe('desligada');
  });

  it('ao encerrar, só diz onde está escrito se houve conversa', async () => {
    voz.conversar();
    await flushPromises();
    voz.encerrar();
    expect(sessao.encerrar).toHaveBeenCalled();
    expect(voz.estado.situacao).toBe('desligada');

    voz.conversar();
    await flushPromises();
    await opcoes.perguntar('Cria um funil');
    voz.encerrar();
    expect(voz.estado.situacao).toBe('fim');
    await vi.advanceTimersByTimeAsync(10000);
    expect(voz.estado.situacao).toBe('desligada');
  });

  it('entrou na senha enquanto a voz ligava ou voltava: liga sem ouvir', async () => {
    let conectar;
    ligarVoz.mockReturnValueOnce(
      new Promise(ok => {
        conectar = () => ok(sessao);
      })
    );
    voz.conversar();
    await flushPromises();
    voz.entrouNoSegredo('senha');
    expect(faixa.enabled).toBe(false);
    conectar();
    await flushPromises();
    expect(voz.estado.situacao).toBe('segredo');
    expect(faixa.enabled).toBe(false);

    voz.saiuDoSegredo();
    expect(voz.estado.situacao).toBe('ligada');
    expect(faixa.enabled).toBe(true);
  });

  it('saiu da tela da senha com a voz já acabada: não liga de novo sozinha', async () => {
    voz.conversar();
    await flushPromises();
    voz.entrouNoSegredo('senha');
    opcoes.aoAcabar('pausa');
    voz.saiuDoSegredo();
    await flushPromises();
    expect(voz.estado.situacao).toBe('pausa');
    expect(ligarVoz).toHaveBeenCalledTimes(1);
  });

  it('sem internet, guarda mesmo antes de a voz perceber a queda', async () => {
    voz.conversar();
    await flushPromises();
    internet(false);
    await voz.escrever('Cria um funil');
    expect(sessao.escrever).not.toHaveBeenCalled();
    expect(voz.estado.guardou).toBe(true);
  });

  it('a internet caiu de novo no meio: o que não chegou continua guardado, na ordem', async () => {
    voz.conversar();
    await flushPromises();
    internet(false);
    opcoes.aoAcabar('caiu');
    ligarVoz.mockRejectedValue(new Error('caiu'));
    await voz.escrever('Um');
    await voz.escrever('Dois');
    motor.perguntar.mockImplementationOnce(async () => {
      internet(false);
      throw Object.assign(new Error('Sem rede.'), { antes: {} });
    });
    internet(true);
    await flushPromises();
    expect(motor.perguntar).toHaveBeenCalledTimes(1);

    internet(true);
    await flushPromises();
    expect(motor.perguntar.mock.calls.map(([pedido]) => pedido)).toEqual([
      'Um',
      'Um',
      'Dois',
    ]);
  });

  it('encerrou sem internet: o que ela escreveu ainda vai; trocou de conta: não vai', async () => {
    voz.conversar();
    await flushPromises();
    internet(false);
    await voz.escrever('Cria um funil');
    voz.encerrar();
    // O recado do fim já saiu da tela quando a internet volta.
    await vi.advanceTimersByTimeAsync(20000);
    expect(voz.estado.situacao).toBe('desligada');
    internet(true);
    await flushPromises();
    expect(motor.perguntar).toHaveBeenCalledTimes(1);
    expect(motor.perguntar.mock.calls[0][2]()).toBe(false);

    voz.conversar();
    await flushPromises();
    internet(false);
    await voz.escrever('Da outra conta');
    voz.desligar();
    voz.esquecerGuardados();
    internet(true);
    await flushPromises();
    expect(motor.perguntar).toHaveBeenCalledTimes(1);
  });

  it('a internet volta durante a despedida: ela sai da tela na hora dela', async () => {
    voz.conversar();
    await flushPromises();
    internet(false);
    await voz.escrever('Cria um funil');
    voz.encerrar();
    internet(true);
    await flushPromises();
    expect(voz.estado.situacao).toBe('fim');
    await vi.advanceTimersByTimeAsync(20000);
    expect(voz.estado.situacao).toBe('desligada');
  });

  it('a rede volta antes de a voz cair: ela conta o que estava guardado', async () => {
    voz.conversar();
    await flushPromises();
    internet(false);
    await voz.escrever('Cria um funil');
    internet(true);
    await flushPromises();
    expect(sessao.escrever.mock.lastCall[0]).toBe('Cria um funil');
    expect(motor.perguntar).not.toHaveBeenCalled();
  });

  it('uma volta de cada vez, e encerrar desiste da que está no meio', async () => {
    voz.conversar();
    await flushPromises();
    opcoes.aoAcabar('caiu');
    let sinal;
    ligarVoz.mockImplementation(recebidas => {
      sinal = recebidas.sinal;
      return new Promise(() => {});
    });
    await vi.advanceTimersByTimeAsync(1000);
    internet(true);
    await flushPromises();
    expect(ligarVoz).toHaveBeenCalledTimes(2);

    voz.encerrar();
    expect(sinal.aborted).toBe(true);
  });

  it('sem voz, o que aconteceu na tela aparece escrito', async () => {
    ligarVoz.mockRejectedValue(new Error('caiu'));
    voz.conversar();
    await flushPromises();
    voz.contar('Conte: mandei.', 'Mandei a mensagem.');
    expect(voz.estado.frase).toBe('Mandei a mensagem.');
  });
});
