// #3606 — a ligação que a agente de IA atendeu: as falas ficam depois do fim (P6), a linha na página Ligações (P4) e a
// resposta ao cliente depois da ligação (P12).
import {
  falasDaAgente,
  linhaDaGravacao,
  problemaDaChaveNaLista,
  respostaDepoisDaLigacao,
} from '../ligacao';

describe('falasDaAgente', () => {
  const oi = { lado: 'agente', texto: 'Oi! Aqui é a Bia.', t: 1 };
  const ola = { lado: 'cliente', texto: 'Olá', t: 3 };

  it('junta as do servidor com as da aba, sem repetir a que veio pelos dois', () => {
    expect(falasDaAgente([oi, ola], [ola, { ...ola, t: 5 }])).toEqual([
      oi,
      ola,
      { ...ola, t: 5 },
    ]);
  });

  it('sem nada, nenhuma fala; fala vazia não entra', () => {
    expect(falasDaAgente(undefined, undefined)).toEqual([]);
    expect(falasDaAgente([{ lado: 'agente', texto: '', t: 1 }], [])).toEqual(
      []
    );
  });
});

describe('respostaDepoisDaLigacao', () => {
  const mensagem = (extras = {}) => ({
    message_type: 1,
    private: false,
    created_at: 200,
    status: 'sent',
    sender: { available_name: 'Marina' },
    ...extras,
  });

  it('a primeira mensagem ao cliente depois da ligação', () => {
    const primeira = mensagem({ created_at: 150 });
    expect(
      respostaDepoisDaLigacao(
        [mensagem(), primeira, mensagem({ created_at: 50 })],
        100
      )
    ).toBe(primeira);
  });

  it('nota privada e mensagem do cliente não contam', () => {
    expect(
      respostaDepoisDaLigacao(
        [mensagem({ private: true }), mensagem({ message_type: 0 })],
        100
      )
    ).toBeNull();
  });

  it('a que falhou, a que ainda está saindo e a automática sem autor não contam', () => {
    expect(
      respostaDepoisDaLigacao(
        [
          mensagem({ status: 'failed' }),
          mensagem({ status: 'progress' }),
          mensagem({ sender: null }),
        ],
        100
      )
    ).toBeNull();
  });

  it('sem a hora da ligação, nada', () => {
    expect(respostaDepoisDaLigacao([mensagem()], null)).toBeNull();
  });
});

describe('linhaDaGravacao da ligação da agente de IA', () => {
  const daIa = (extras = {}) => ({
    agenteIa: { id: 7, name: 'Bia' },
    status: 'completed',
    gravacao: null,
    resumo: null,
    ...extras,
  });

  it('o resumo das falas aparece sem esperar a gravação', () => {
    expect(
      linhaDaGravacao(
        daIa({ resumo: { estado: 'pronto', quis: 'Cotar viagem' } })
      )
    ).toEqual({
      tipo: 'pronto',
      quis: 'Cotar viagem',
      motivo: false,
      combinado: '',
    });
  });

  it('em curso, diz que a agente está na ligação', () => {
    expect(linhaDaGravacao(daIa({ status: 'in-progress' }))).toEqual({
      tipo: 'ia_ao_vivo',
      nome: 'Bia',
    });
  });

  it('o resumo sendo feito, ou o caminho para a conversa: a linha nunca fica muda', () => {
    expect(linhaDaGravacao(daIa({ resumo: { estado: 'fazendo' } }))).toEqual({
      tipo: 'ia_fazendo',
    });
    expect(linhaDaGravacao(daIa())).toEqual({ tipo: 'ia_na_conversa' });
    expect(linhaDaGravacao(daIa({ resumo: { estado: 'nao_deu' } }))).toEqual({
      tipo: 'ia_na_conversa',
    });
  });

  it('a que o áudio não abriu (perdida) não diz que há o que ver na conversa', () => {
    expect(linhaDaGravacao(daIa({ status: 'no-answer' }))).toBeNull();
  });

  it('a ligação de pessoa sem gravação continua sem linha', () => {
    expect(linhaDaGravacao(daIa({ agenteIa: undefined }))).toBeNull();
  });
});

describe('problemaDaChaveNaLista com a ligação da agente de IA', () => {
  it('o resumo das falas parado pela chave entra na faixa, sem gravação', () => {
    expect(
      problemaDaChaveNaLista([
        { agenteIa: { id: 7, name: 'Bia' }, resumo: { estado: 'sem_credito' } },
      ])
    ).toBe('sem_credito');
    expect(
      problemaDaChaveNaLista([{ resumo: { estado: 'sem_credito' } }])
    ).toBeNull();
  });
});
