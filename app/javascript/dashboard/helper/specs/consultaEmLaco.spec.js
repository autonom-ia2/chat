import { consultaEmLaco } from '../consultaEmLaco';

const esconderAba = escondida => {
  Object.defineProperty(document, 'hidden', {
    configurable: true,
    get: () => escondida,
  });
  document.dispatchEvent(new Event('visibilitychange'));
};

// Uma consulta que só termina quando o teste manda.
const consultaControlada = () => {
  const pendentes = [];
  const consultar = vi.fn(
    () =>
      new Promise((pronto, falhou) => {
        pendentes.push({ pronto, falhou });
      })
  );
  const terminar = async (falha = false) => {
    const { pronto, falhou } = pendentes.shift();
    if (falha) falhou(new Error('sem resposta'));
    else pronto();
    await vi.advanceTimersByTimeAsync(0);
  };
  return { consultar, terminar };
};

describe('consultaEmLaco (#3599)', () => {
  let parar;

  beforeEach(() => {
    vi.useFakeTimers();
    esconderAba(false);
  });

  afterEach(() => {
    parar?.();
    parar = null;
    vi.useRealTimers();
    esconderAba(false);
  });

  it('consulta na hora e só marca a próxima depois que a anterior termina', async () => {
    const { consultar, terminar } = consultaControlada();
    parar = consultaEmLaco(consultar, 10000);
    expect(consultar).toHaveBeenCalledTimes(1);

    // O servidor está lento: passam 35 s e nenhuma consulta nova sai por cima.
    await vi.advanceTimersByTimeAsync(35000);
    expect(consultar).toHaveBeenCalledTimes(1);

    await terminar();
    await vi.advanceTimersByTimeAsync(9999);
    expect(consultar).toHaveBeenCalledTimes(1);
    await vi.advanceTimersByTimeAsync(1);
    expect(consultar).toHaveBeenCalledTimes(2);
  });

  it('a consulta que falhou não para o laço', async () => {
    const { consultar, terminar } = consultaControlada();
    parar = consultaEmLaco(consultar, 10000);

    await terminar(true);
    await vi.advanceTimersByTimeAsync(10000);

    expect(consultar).toHaveBeenCalledTimes(2);
  });

  it('com a aba escondida, para; quando ela aparece, consulta na hora e segue', async () => {
    const { consultar, terminar } = consultaControlada();
    parar = consultaEmLaco(consultar, 10000);
    await terminar();

    esconderAba(true);
    await vi.advanceTimersByTimeAsync(60000);
    expect(consultar).toHaveBeenCalledTimes(1);

    esconderAba(false);
    expect(consultar).toHaveBeenCalledTimes(2);
    await terminar();
    await vi.advanceTimersByTimeAsync(10000);
    expect(consultar).toHaveBeenCalledTimes(3);
  });

  it('a aba escondida no meio de uma consulta: ela termina e nada mais sai até a aba voltar', async () => {
    const { consultar, terminar } = consultaControlada();
    parar = consultaEmLaco(consultar, 10000);

    esconderAba(true);
    await terminar();
    await vi.advanceTimersByTimeAsync(60000);
    expect(consultar).toHaveBeenCalledTimes(1);

    esconderAba(false);
    expect(consultar).toHaveBeenCalledTimes(2);
  });

  it('a aba volta com uma consulta em andamento: não sai outra por cima', async () => {
    const { consultar, terminar } = consultaControlada();
    parar = consultaEmLaco(consultar, 10000);

    esconderAba(true);
    esconderAba(false);
    expect(consultar).toHaveBeenCalledTimes(1);

    await terminar();
    await vi.advanceTimersByTimeAsync(10000);
    expect(consultar).toHaveBeenCalledTimes(2);
  });

  it('parar: nada mais é consultado, nem com a aba voltando', async () => {
    const { consultar, terminar } = consultaControlada();
    parar = consultaEmLaco(consultar, 10000);

    parar();
    await terminar();
    await vi.advanceTimersByTimeAsync(60000);
    esconderAba(true);
    esconderAba(false);

    expect(consultar).toHaveBeenCalledTimes(1);
  });
});
