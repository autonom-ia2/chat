import { setActivePinia, createPinia } from 'pinia';
import { ESTADOS } from 'dashboard/components-next/call/waha/estados';
import { useLigacoesWahaStore } from '../ligacoesWaha';

const toque = (id, extra = {}) => ({
  id,
  call_id: `C${id}`,
  provider: 'waha',
  conversation_id: 100 + id,
  conversation_display_id: id,
  inbox_id: 7,
  inbox_name: 'Vendas',
  caller: { name: 'Carlos Pereira', phone: '+5511999990000' },
  ...extra,
});

describe('ligações da caixa WAHA no painel (#3502)', () => {
  let ligacoes;
  beforeEach(() => {
    setActivePinia(createPinia());
    ligacoes = useLigacoesWahaStore();
  });

  it('o toque abre um cartão só por ligação', () => {
    ligacoes.tocou(toque(1));
    ligacoes.tocou(toque(1));

    expect(ligacoes.ligacoes).toHaveLength(1);
    expect(ligacoes.ligacoes[0]).toMatchObject({
      estado: ESTADOS.TOCANDO,
      caixa: 'Vendas',
      contato: { nome: 'Carlos Pereira' },
    });
  });

  it('um colega atendeu: o cartão que ainda toca diz quem; eu em outra aba: sai do caminho', () => {
    ligacoes.tocou(toque(1));
    ligacoes.tocou(toque(2));

    ligacoes.atendida(
      { id: 1, accepted_by_agent_id: 9, accepted_by_agent_name: 'Ana Souza' },
      5
    );
    ligacoes.atendida({ id: 2, accepted_by_agent_id: 5 }, 5);

    expect(ligacoes.ligacoes).toHaveLength(1);
    expect(ligacoes.ligacoes[0]).toMatchObject({
      id: 1,
      estado: ESTADOS.POR_COLEGA,
      colega: 'Ana Souza',
    });
  });

  it('duas ligações na mesma caixa: a minha em curso não muda quando a outra é atendida por um colega', () => {
    ligacoes.tocou(toque(1));
    ligacoes.tocou(toque(2));
    ligacoes.mudar(1, { estado: ESTADOS.EM_LIGACAO, inicio: Date.now() });

    ligacoes.atendida(
      { id: 2, accepted_by_agent_id: 9, accepted_by_agent_name: 'Ana Souza' },
      5
    );

    expect(ligacoes.emCurso.id).toBe(1);
    expect(ligacoes.ligacoes.find(l => l.id === 2).estado).toBe(
      ESTADOS.POR_COLEGA
    );
  });

  it.each([
    ['caller_cancelled', ESTADOS.PERDIDA],
    ['ringing_timeout', ESTADOS.PERDIDA],
    ['accepted_elsewhere', ESTADOS.NO_CELULAR],
  ])('tocando e terminou com %s: %s', (motivo, estado) => {
    ligacoes.tocou(toque(1));
    ligacoes.terminou({ id: 1, end_reason: motivo });

    expect(ligacoes.ligacoes[0].estado).toBe(estado);
  });

  it('o toque passou do limite sem aviso do fim (ou o atender ficou incerto): vira "Ligação perdida"', () => {
    ligacoes.tocou(toque(1));
    ligacoes.tocou(toque(2));
    ligacoes.mudar(2, { estado: ESTADOS.INCERTO });

    ligacoes.terminou({ id: 1, end_reason: 'ringing_timeout' });
    ligacoes.terminou({ id: 2, end_reason: 'ringing_timeout' });

    expect(ligacoes.ligacoes.map(l => l.estado)).toEqual([
      ESTADOS.PERDIDA,
      ESTADOS.PERDIDA,
    ]);
  });

  it('recusada (aqui ou no celular): o cartão some', () => {
    ligacoes.tocou(toque(1));
    ligacoes.terminou({ id: 1, end_reason: 'rejected_elsewhere' });

    expect(ligacoes.ligacoes).toHaveLength(0);
  });

  it.each([
    ['hangup_remote', ESTADOS.ENCERRADA],
    ['agent_disconnected', ESTADOS.CAIU],
    ['media_failed', ESTADOS.SEM_SOM],
  ])('em ligação e terminou com %s: %s, com a duração', (motivo, estado) => {
    ligacoes.tocou(toque(1));
    ligacoes.mudar(1, { estado: ESTADOS.EM_LIGACAO, inicio: Date.now() });

    ligacoes.terminou({ id: 1, end_reason: motivo, duration_seconds: 75 });

    expect(ligacoes.ligacoes[0]).toMatchObject({ estado, duracaoFinal: 75 });
    expect(ligacoes.emCurso).toBeUndefined();
  });

  it('o áudio fechou antes do aviso: o aviso do servidor ainda corrige para "caiu"', () => {
    ligacoes.tocou(toque(1));
    ligacoes.mudar(1, {
      estado: ESTADOS.ENCERRADA,
      fimProvisorio: true,
      inicio: Date.now(),
    });

    ligacoes.terminou({ id: 1, end_reason: 'agent_disconnected' });

    expect(ligacoes.ligacoes[0]).toMatchObject({
      estado: ESTADOS.CAIU,
      fimProvisorio: false,
    });
  });

  it('cartão já encerrado não muda com um aviso atrasado', () => {
    ligacoes.tocou(toque(1));
    ligacoes.mudar(1, { estado: ESTADOS.ENCERRADA, inicio: Date.now() });

    ligacoes.terminou({ id: 1, end_reason: 'agent_disconnected' });

    expect(ligacoes.ligacoes[0].estado).toBe(ESTADOS.ENCERRADA);
  });

  it('a página recarregou no meio da ligação: volta reconectando, com o relógio de antes', () => {
    ligacoes.retomar(toque(1, { started_at: 1700000000 }));

    expect(ligacoes.emCurso).toMatchObject({
      estado: ESTADOS.RECONECTANDO,
      inicio: 1700000000000,
    });
  });

  it('#3530: conta os toques até a agente de IA e mostra quem atendeu quando é ela', () => {
    ligacoes.tocou(toque(1));
    const antes = Date.now();
    ligacoes.agenteVaiAtender({ id: 1, agente: 'Bia', segundos: 10 });

    expect(ligacoes.ligacoes[0].agente).toBe('Bia');
    expect(ligacoes.ligacoes[0].agenteAte).toBeGreaterThanOrEqual(
      antes + 10000
    );

    ligacoes.atendida(
      {
        id: 1,
        accepted_by_agent_id: null,
        accepted_by_agent_name: 'Bia',
        agente_ia: true,
      },
      7
    );

    expect(ligacoes.ligacoes[0]).toMatchObject({
      estado: ESTADOS.POR_COLEGA,
      colega: 'Bia',
      agenteIa: true,
      agenteAte: null,
    });
  });

  it('#3530: guarda as falas ao vivo por ligação e solta no fim', () => {
    ligacoes.fala({
      id: 1,
      call_id: 'abc',
      lado: 'agente',
      texto: 'Oi!',
      t: 1,
    });
    ligacoes.fala({
      id: 1,
      call_id: 'abc',
      lado: 'cliente',
      texto: 'Olá',
      t: 3,
    });

    expect(ligacoes.falas.abc).toEqual([
      { lado: 'agente', texto: 'Oi!', t: 1 },
      { lado: 'cliente', texto: 'Olá', t: 3 },
    ]);

    ligacoes.terminou({ id: 1, call_id: 'abc', end_reason: 'agent_hangup' });

    expect(ligacoes.falas.abc).toBeUndefined();
  });
});

describe('ligação feita pelo atendente (#3509)', () => {
  let ligacoes;
  const pedido = (extra = {}) => ({
    ref: 'r-1',
    conversationDisplayId: 42,
    inboxId: 7,
    caixa: 'Vendas',
    contato: { nome: 'Carlos Pereira' },
    ...extra,
  });
  const registrar = () => {
    const provisorio = ligacoes.pedirLigacao(pedido());
    ligacoes.registrada(provisorio, {
      id: 90,
      call_id: 'M90',
      conversation_id: 500,
    });
  };

  beforeEach(() => {
    setActivePinia(createPinia());
    ligacoes = useLigacoesWahaStore();
  });

  it('o cartão aparece já, abrindo o microfone, e conta como em curso', () => {
    const id = ligacoes.pedirLigacao(pedido());

    expect(id).toBe('saida-r-1');
    expect(ligacoes.emCurso).toMatchObject({
      id: 'saida-r-1',
      estado: ESTADOS.ABRINDO_MICROFONE,
      conversationDisplayId: 42,
      caixa: 'Vendas',
      contato: { nome: 'Carlos Pereira', telefone: '' },
    });
    expect(ligacoes.emCurso.saida).toEqual({});
  });

  it('uma ligação por vez: com outra em curso, o pedido não abre cartão', () => {
    ligacoes.tocou(toque(1));
    ligacoes.mudar(1, { estado: ESTADOS.EM_LIGACAO, inicio: Date.now() });

    expect(ligacoes.pedirLigacao(pedido())).toBeNull();
    expect(ligacoes.ligacoes).toHaveLength(1);
  });

  it('o servidor registrou: o cartão troca para o id do registro e "chamando", ainda em curso', () => {
    registrar();

    expect(ligacoes.ligacoes).toHaveLength(1);
    expect(ligacoes.emCurso).toMatchObject({
      id: 90,
      callId: 'M90',
      conversationId: 500,
      estado: ESTADOS.CHAMANDO,
    });
  });

  it('o cliente atendeu: em ligação, com o relógio do servidor; o aviso repetido não muda nada', () => {
    registrar();

    ligacoes.atendida({ id: 90, started_at: 1700000000 }, 5);
    ligacoes.atendida({ id: 90, started_at: 1800000000 }, 5);

    expect(ligacoes.emCurso).toMatchObject({
      estado: ESTADOS.EM_LIGACAO,
      inicio: 1700000000000,
    });
  });

  it.each([
    ['busy', ESTADOS.OCUPADO],
    ['rejected_remote', ESTADOS.RECUSADA],
    ['ringing_timeout', ESTADOS.NAO_ATENDEU],
    ['unreachable', ESTADOS.NAO_CHEGOU],
    ['motivo_novo', ESTADOS.NAO_ATENDEU],
    ['agent_disconnected', ESTADOS.CAIU],
    ['media_failed', ESTADOS.CAIU],
  ])('chamando e terminou com %s: %s', (motivo, estado) => {
    registrar();

    ligacoes.terminou({ id: 90, end_reason: motivo });

    expect(ligacoes.ligacoes[0].estado).toBe(estado);
    expect(ligacoes.emCurso).toBeUndefined();
  });

  it.each(['cancelled_here', 'agent_hangup'])(
    'cancelada aqui (%s): o cartão some',
    motivo => {
      registrar();

      ligacoes.terminou({ id: 90, end_reason: motivo });

      expect(ligacoes.ligacoes).toHaveLength(0);
    }
  );

  it('encerrada com duração sem o aviso de que atendeu: houve conversa, não "não atendeu"', () => {
    registrar();

    ligacoes.terminou({
      id: 90,
      end_reason: 'hangup_remote',
      duration_seconds: 65,
    });

    expect(ligacoes.ligacoes[0]).toMatchObject({
      estado: ESTADOS.ENCERRADA,
      duracaoFinal: 65,
    });
  });

  it('a página recarregou no meio da ligação feita: volta como feita', () => {
    ligacoes.retomar({
      id: 90,
      call_id: 'M90',
      direction: 'outbound',
      started_at: 1700000000,
      caller: { name: 'Carlos Pereira' },
    });

    expect(ligacoes.emCurso).toMatchObject({
      estado: ESTADOS.RECONECTANDO,
      saida: {},
    });
  });

  it('atendida e encerrada: como a recebida, com a duração', () => {
    registrar();
    ligacoes.atendida({ id: 90, started_at: 1700000000 }, 5);

    ligacoes.terminou({
      id: 90,
      end_reason: 'hangup_remote',
      duration_seconds: 65,
    });

    expect(ligacoes.ligacoes[0]).toMatchObject({
      estado: ESTADOS.ENCERRADA,
      duracaoFinal: 65,
    });
  });
});
