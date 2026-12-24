import { useVoltaDeQuemVeioDoAgente } from '../../composables/useVoltaAoAgente';
import {
  esquecerVolta,
  guardarVolta,
  lerVolta,
} from '../../utils/voltaAoAgente';

const rota = vi.hoisted(() => ({ params: { accountId: '1' }, query: {} }));
vi.mock('vue-router', () => ({ useRoute: () => rota }));
vi.mock('vue-i18n', () => ({
  useI18n: () => ({ t: (_, { nome }) => `Voltar para ${nome}` }),
}));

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

  it('de volta do login de fora, a tela em que o painel abriu mostra a volta', () => {
    const abriu = type =>
      vi
        .spyOn(window.performance, 'getEntriesByType')
        .mockReturnValue([
          { type, name: 'https://app.exemplo/app/inboxes/9/?x=1' },
        ]);
    const volta = () => useVoltaDeQuemVeioDoAgente()?.rotulo;
    guardarVolta(CLARA);
    rota.path = '/app/inboxes/9';
    abriu('navigate');
    expect(volta()).toBe('Voltar para Clara');
    rota.path = '/app/inboxes/new';
    expect(volta()).toBeUndefined();
    rota.path = '/app/inboxes/9';
    abriu('reload');
    expect(volta()).toBeUndefined();
    vi.restoreAllMocks();
  });

  it('vence depois de algumas horas', () => {
    vi.useFakeTimers();
    guardarVolta(CLARA);
    vi.advanceTimersByTime(4 * 60 * 60 * 1000);
    expect(lerVolta({ conta: 1, passo: 'conectar' })).toBeNull();
  });
});
