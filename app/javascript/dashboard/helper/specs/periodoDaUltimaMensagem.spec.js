import {
  intervaloDoPeriodo,
  noIntervalo,
  periodoLigado,
  ultimaMensagemEm,
} from '../periodoDaUltimaMensagem';

const FUSO = 'America/Sao_Paulo';
// 14/12/2026 10:00 em São Paulo (UTC-3).
const AGORA = Date.UTC(2026, 11, 14, 13, 0) / 1000;

describe('periodoDaUltimaMensagem (#3901)', () => {
  it('hoje, 7 e 30 dias contam hoje como o último dia', () => {
    expect(intervaloDoPeriodo('hoje', AGORA, FUSO)).toEqual({
      de: '2026-12-14',
      ate: '2026-12-14',
    });
    expect(intervaloDoPeriodo('7', AGORA, FUSO)).toEqual({
      de: '2026-12-08',
      ate: '2026-12-14',
    });
    expect(intervaloDoPeriodo('30', AGORA, FUSO)).toEqual({
      de: '2026-11-15',
      ate: '2026-12-14',
    });
  });

  it('"hoje" é o dia do fuso: 23h de São Paulo já é amanhã em UTC', () => {
    const vinteETres = Date.UTC(2026, 11, 15, 2, 0) / 1000;
    expect(intervaloDoPeriodo('hoje', vinteETres, FUSO).ate).toBe('2026-12-14');
  });

  it('datas escolhidas valem como vieram, e ao contrário também', () => {
    expect(
      intervaloDoPeriodo({ de: '2026-12-14', ate: '2026-12-07' }, AGORA, FUSO)
    ).toEqual({ de: '2026-12-07', ate: '2026-12-14' });
  });

  it('qualquer dia não filtra', () => {
    expect(intervaloDoPeriodo('qualquer', AGORA, FUSO)).toBeNull();
    expect(periodoLigado('qualquer')).toBe(false);
    expect(periodoLigado('7')).toBe(true);
    expect(noIntervalo(1, null, FUSO)).toBe(true);
  });

  it('a conversa entra pelo dia da última mensagem no fuso', () => {
    const intervalo = { de: '2026-12-14', ate: '2026-12-14' };
    // 14/12 01:00 UTC = 13/12 22:00 em São Paulo.
    expect(noIntervalo(Date.UTC(2026, 11, 14, 1) / 1000, intervalo, FUSO)).toBe(
      false
    );
    expect(noIntervalo(Date.UTC(2026, 11, 14, 4) / 1000, intervalo, FUSO)).toBe(
      true
    );
    expect(noIntervalo(undefined, intervalo, FUSO)).toBe(false);
  });

  it('a última mensagem é a do cliente ou do atendente, sem atividade e sem nota interna', () => {
    const chat = {
      messages: [
        { id: 1, message_type: 0, created_at: 100 },
        { id: 3, message_type: 1, private: true, created_at: 300 },
        { id: 4, message_type: 2, created_at: 400 },
      ],
      last_non_activity_message: { id: 2, message_type: 1, created_at: 200 },
    };
    expect(ultimaMensagemEm(chat)).toBe(200);
    expect(
      ultimaMensagemEm({
        messages: [{ id: 5, message_type: 2, created_at: 9 }],
      })
    ).toBeNull();
  });

  it('o envio provisório (ainda sem resposta) não conta', () => {
    const chat = {
      messages: [
        { id: 1, message_type: 0, created_at: 100 },
        { id: 'uuid-do-envio', message_type: 1, created_at: 900 },
      ],
    };
    expect(ultimaMensagemEm(chat)).toBe(100);
  });
});
