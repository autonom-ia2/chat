import {
  esquecerVolta,
  guardarVolta,
  lerVolta,
} from '../../utils/voltaAoAgente';

const CLARA = { conta: 1, passo: 'conectar', id: 7, nome: 'Clara' };

describe('voltaAoAgente', () => {
  beforeEach(() => window.sessionStorage.clear());
  afterEach(() => vi.useRealTimers());

  it('devolve o agente só na mesma conta e no mesmo passo', () => {
    guardarVolta(CLARA);
    expect(lerVolta({ conta: '1', passo: 'conectar' })).toEqual({
      id: 7,
      nome: 'Clara',
    });
    expect(lerVolta({ conta: 2, passo: 'conectar' })).toBeNull();
    expect(lerVolta({ conta: 1, passo: 'seguros' })).toBeNull();
    esquecerVolta();
    expect(lerVolta({ conta: 1, passo: 'conectar' })).toBeNull();
  });

  it('vence depois de algumas horas', () => {
    vi.useFakeTimers();
    guardarVolta(CLARA);
    vi.advanceTimersByTime(4 * 60 * 60 * 1000);
    expect(lerVolta({ conta: 1, passo: 'conectar' })).toBeNull();
  });
});
