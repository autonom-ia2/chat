import { effectScope } from 'vue';
import {
  ESPERA_DE_QUEM_PASSA,
  PARADA_QUE_RECOMECA,
  trocouDeConversa,
  useAoFicar,
} from '../useAoFicar';

describe('#3401 useAoFicar', () => {
  let pedir;
  let aoFicar;
  let tela;

  // Cada troca avisa antes e, como nas peças da conversa, pede a mesma função.
  const trocar = (depoisDe = 500) => {
    vi.advanceTimersByTime(depoisDe);
    trocouDeConversa();
    aoFicar(pedir);
  };

  beforeEach(() => {
    vi.useFakeTimers();
    pedir = vi.fn();
    tela = effectScope();
    aoFicar = tela.run(useAoFicar);
  });

  afterEach(() => {
    tela.stop();
    vi.runAllTimers();
    vi.useRealTimers();
  });

  it('pede na hora quando a tela abre sem troca de conversa', () => {
    aoFicar(pedir);
    expect(pedir).toHaveBeenCalledTimes(1);
  });

  it('pede na hora na primeira abertura e na seguinte, o clique errado', () => {
    trocar();
    expect(pedir).toHaveBeenCalledTimes(1);
    trocar();
    expect(pedir).toHaveBeenCalledTimes(2);
  });

  it('pede na hora em toda abertura de quem fica em cada conversa', () => {
    for (let i = 1; i <= 5; i += 1) {
      trocar(PARADA_QUE_RECOMECA);
      expect(pedir).toHaveBeenCalledTimes(i);
    }
  });

  it('passando por 20 conversas em 10 s, pede nas duas primeiras e na que a pessoa ficou', () => {
    for (let i = 0; i < 20; i += 1) trocar();
    expect(pedir).toHaveBeenCalledTimes(2);

    vi.advanceTimersByTime(ESPERA_DE_QUEM_PASSA - 1);
    expect(pedir).toHaveBeenCalledTimes(2);
    vi.advanceTimersByTime(1);
    expect(pedir).toHaveBeenCalledTimes(3);
  });

  it('volta a pedir na hora depois de uma parada maior', () => {
    for (let i = 0; i < 5; i += 1) trocar();
    vi.advanceTimersByTime(PARADA_QUE_RECOMECA);
    pedir.mockClear();

    trocar();
    expect(pedir).toHaveBeenCalledTimes(1);
  });

  it('uma parada curta no meio pede a conversa em que a pessoa parou e não recomeça a contagem', () => {
    for (let i = 0; i < 5; i += 1) trocar();
    pedir.mockClear();

    vi.advanceTimersByTime(ESPERA_DE_QUEM_PASSA);
    expect(pedir).toHaveBeenCalledTimes(1);
    trocar(200);
    trocar();
    expect(pedir).toHaveBeenCalledTimes(1);
  });

  it('a peça que abre depois de a pessoa ficar pede na hora', () => {
    for (let i = 0; i < 5; i += 1) trocar();
    vi.advanceTimersByTime(ESPERA_DE_QUEM_PASSA);
    pedir.mockClear();

    aoFicar(pedir);
    expect(pedir).toHaveBeenCalledTimes(1);
  });

  it('não pede nada pela peça que saiu da tela durante a espera', () => {
    for (let i = 0; i < 5; i += 1) trocar();
    pedir.mockClear();
    tela.stop();

    vi.advanceTimersByTime(ESPERA_DE_QUEM_PASSA);
    expect(pedir).not.toHaveBeenCalled();
  });
});
