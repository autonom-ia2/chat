import { duracaoPorExtenso, resumoDaLigacao } from '../ligacao';

const t = (chave, valores) => `${chave}:${JSON.stringify(valores)}`;

describe('linha da ligação atendida pelo painel (#3502)', () => {
  it('traz quem atendeu, a duração e se caiu', () => {
    expect(
      resumoDaLigacao({
        wahaCallSummary: {
          outcome: 'accepted',
          agente: 'Marina Alves',
          duracao: 192,
          caiu: true,
        },
      })
    ).toMatchObject({
      resultado: 'accepted',
      agente: 'Marina Alves',
      duracao: 192,
      caiu: true,
      noCelular: false,
    });
  });

  it('sem o painel, fica como hoje', () => {
    expect(
      resumoDaLigacao({ wahaCallSummary: { outcome: 'missed' } })
    ).toMatchObject({ agente: '', duracao: null, caiu: false });
  });

  it('a duração por extenso', () => {
    expect(duracaoPorExtenso(192, t)).toBe(
      'LIGACAO_NO_PAINEL.CONVERSA.MINUTOS:{"min":3,"seg":"12"}'
    );
    expect(duracaoPorExtenso(65, t)).toBe(
      'LIGACAO_NO_PAINEL.CONVERSA.MINUTOS:{"min":1,"seg":"05"}'
    );
    expect(duracaoPorExtenso(45, t)).toBe(
      'LIGACAO_NO_PAINEL.CONVERSA.SEGUNDOS:{"seg":45}'
    );
    expect(duracaoPorExtenso(null, t)).toBe('');
  });
});
