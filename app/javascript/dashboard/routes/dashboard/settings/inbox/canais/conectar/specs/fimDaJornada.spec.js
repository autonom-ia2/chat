import {
  esquecerVoltaAoGuia,
  guardarVoltaAoGuia,
  useFimDaJornada,
  veioDoGuia,
} from '../fimDaJornada';

vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: chave => chave }) }));
vi.mock('vue-router', () => ({
  useRoute: () => ({ params: { accountId: '7' } }),
}));

describe('useFimDaJornada', () => {
  const fim = canal =>
    useFimDaJornada({
      canal: () => canal,
      conversas: () => ({ name: 'inbox_dashboard' }),
      rotulo: () => 'Abrir Conversas',
    });
  const TWILIO = { channel_type: 'Channel::TwilioSms', medium: 'whatsapp' };
  afterEach(() => {
    vi.useRealTimers();
    esquecerVoltaAoGuia();
  });

  it('termina nas conversas do canal', () => {
    const { destino, rotulo, comOGuia } = fim(TWILIO);
    expect(comOGuia.value).toBe(false);
    expect(destino.value.name).toBe('inbox_dashboard');
    expect(rotulo.value).toBe('Abrir Conversas');
  });

  it('quem veio do Guia volta para ele, e o botão diz isso', () => {
    guardarVoltaAoGuia(7);
    const { destino, rotulo, comOGuia } = fim(TWILIO);
    expect(comOGuia.value).toBe(true);
    expect(destino.value.name).toBe('first_steps');
    expect(rotulo.value).toContain('CONTINUAR_COM_O_GUIA');
  });

  it('desistiu do oficial e conectou o e-mail: vai para as conversas', () => {
    guardarVoltaAoGuia(7);
    const { destino } = fim({ channel_type: 'Channel::Email' });
    expect(destino.value.name).toBe('inbox_dashboard');
  });

  it('a página recarregou enquanto ela copiava os dados: a volta continua', async () => {
    guardarVoltaAoGuia('7');
    vi.resetModules();
    const depois = await import('../fimDaJornada');
    expect(depois.veioDoGuia(7)).toBe(true);
  });

  it('vale para a conta dela, e por algumas horas', () => {
    guardarVoltaAoGuia(7);
    expect(veioDoGuia(8)).toBe(false);
    vi.useFakeTimers({ now: Date.now() + 4 * 60 * 60 * 1000 });
    expect(veioDoGuia(7)).toBe(false);
  });
});
