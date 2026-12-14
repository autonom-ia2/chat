import { CALL_KIND, getCallKind } from '../constants';

describe('getCallKind', () => {
  it('a ligação feita pela caixa WAHA que o cliente recusou: sem resposta (#3509)', () => {
    expect(
      getCallKind({
        provider: 'waha',
        status: 'rejected',
        direction: 'outbound',
      })
    ).toBe(CALL_KIND.NO_REPLY);
  });

  it.each(['twilio', 'whatsapp'])(
    '%s recusada continua como falha, feita ou recebida',
    provider => {
      expect(
        getCallKind({ provider, status: 'rejected', direction: 'outbound' })
      ).toBe(CALL_KIND.FAILED);
      expect(
        getCallKind({ provider, status: 'rejected', direction: 'inbound' })
      ).toBe(CALL_KIND.FAILED);
    }
  );

  it('recebida recusada na caixa WAHA continua como falha', () => {
    expect(
      getCallKind({
        provider: 'waha',
        status: 'rejected',
        direction: 'inbound',
      })
    ).toBe(CALL_KIND.FAILED);
  });

  it('não atendida: perdida se recebida, sem resposta se feita', () => {
    expect(
      getCallKind({
        provider: 'twilio',
        status: 'no-answer',
        direction: 'inbound',
      })
    ).toBe(CALL_KIND.MISSED);
    expect(
      getCallKind({
        provider: 'twilio',
        status: 'no-answer',
        direction: 'outbound',
      })
    ).toBe(CALL_KIND.NO_REPLY);
  });
});
