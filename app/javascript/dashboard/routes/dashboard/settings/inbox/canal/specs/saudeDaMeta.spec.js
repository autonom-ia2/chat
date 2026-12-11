import { VEREDITOS, limitePorDia, vereditoDaMeta } from '../saudeDaMeta';

// #3669: os campos da Meta viram uma frase só na Visão geral do WhatsApp oficial.
describe('vereditoDaMeta', () => {
  it('waits while the first answer from Meta is on the way', () => {
    expect(vereditoDaMeta({ carregando: true })).toBe(VEREDITOS.CARREGANDO);
    expect(vereditoDaMeta({})).toBeNull();
  });

  it('tells a revoked access apart from Meta not answering', () => {
    expect(vereditoDaMeta({ erro: { type: 'authorization' } })).toBe(
      VEREDITOS.ACESSO
    );
    expect(vereditoDaMeta({ erro: { type: 'generic' } })).toBe(
      VEREDITOS.SEM_RESPOSTA
    );
  });

  // #3669 (A3): o que a pessoa (ou a gente) precisa consertar vem antes da qualidade, com o passo no próprio cartão.
  it('puts a limited number and a missing webhook ahead of quality', () => {
    const url = 'https://app.exemplo.test/webhooks/whatsapp/+5511900000001';
    expect(
      vereditoDaMeta({ dados: { status: 'RESTRICTED', quality_rating: 'RED' } })
    ).toBe(VEREDITOS.NUMERO);
    expect(
      vereditoDaMeta({
        dados: {
          quality_rating: 'YELLOW',
          webhook_configuration: null,
          expected_webhook_url: url,
        },
      })
    ).toBe(VEREDITOS.WEBHOOK);
    expect(
      vereditoDaMeta({
        dados: {
          quality_rating: 'GREEN',
          webhook_configuration: { phone_number: url },
          expected_webhook_url: url,
        },
      })
    ).toBe(VEREDITOS.BOM);
    // Sem a informação do webhook, não afirma problema.
    expect(vereditoDaMeta({ dados: { quality_rating: 'GREEN' } })).toBe(
      VEREDITOS.BOM
    );
  });

  it('puts a quality alert ahead of a name under review', () => {
    expect(
      vereditoDaMeta({
        dados: { quality_rating: 'YELLOW', name_status: 'PENDING_REVIEW' },
      })
    ).toBe(VEREDITOS.QUALIDADE);
    expect(vereditoDaMeta({ dados: { quality_rating: 'RED' } })).toBe(
      VEREDITOS.QUALIDADE
    );
    expect(
      vereditoDaMeta({
        dados: { quality_rating: 'GREEN', name_status: 'PENDING_REVIEW' },
      })
    ).toBe(VEREDITOS.EM_ANALISE);
  });

  it('is good otherwise, even when Meta does not rate the number yet', () => {
    expect(vereditoDaMeta({ dados: { quality_rating: 'GREEN' } })).toBe(
      VEREDITOS.BOM
    );
    expect(vereditoDaMeta({ dados: {} })).toBe(VEREDITOS.BOM);
  });
});

describe('limitePorDia', () => {
  it('reads the daily limit of each Meta tier', () => {
    expect(limitePorDia('TIER_1K')).toBe(1000);
    expect(limitePorDia('TIER_100K')).toBe(100000);
    expect(limitePorDia('TIER_UNLIMITED')).toBe(Infinity);
    expect(limitePorDia('UNKNOWN')).toBeNull();
  });
});
