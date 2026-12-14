import { setActivePinia, createPinia } from 'pinia';
import { ESTADOS } from 'dashboard/components-next/call/waha/estados';
import {
  destinoDaReconexao,
  estadoAoAbrirOAudio,
  useLigacoesWahaStore,
} from '../ligacoesWaha';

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

  it('o toque já traz a agente de IA e a hora em que ela atende (#3530): o cartão não abre com "Recusar"', () => {
    ligacoes.tocou(
      toque(1, {
        agente: 'Bia',
        agente_ate: 1800000000,
        tocando_ha: 10,
      })
    );
    ligacoes.tocou(toque(2));

    expect(ligacoes.ligacoes.find(l => l.id === 1)).toMatchObject({
      agente: 'Bia',
      agenteAte: 1800000000000,
      // O limite do toque conta de quando ele começou, não de quando a página abriu.
    });
    expect(
      Date.now() - ligacoes.ligacoes.find(l => l.id === 1).chegouEm
    ).toBeGreaterThanOrEqual(10000);
    expect(ligacoes.ligacoes.find(l => l.id === 2)).toMatchObject({
      agente: '',
      agenteAte: null,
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

  it('#3606 C6: o toque traz a dona da conversa, e o aviso da agente a mantém ou troca', () => {
    ligacoes.tocou(
      toque(1, { agente: 'Bia', agente_dona: 'Marina', agente_dona_id: 9 })
    );
    expect(ligacoes.ligacoes[0]).toMatchObject({ dona: 'Marina', donaId: 9 });

    ligacoes.agenteVaiAtender({ id: 1, agente: 'Bia', segundos: 20 });
    expect(ligacoes.ligacoes[0].dona).toBe('Marina');

    ligacoes.agenteVaiAtender({
      id: 1,
      agente: 'Bia',
      segundos: 20,
      dona: 'Ana',
    });
    expect(ligacoes.ligacoes[0].dona).toBe('Ana');

    ligacoes.tocou(toque(2));
    expect(ligacoes.ligacoes.find(l => l.id === 2)).toMatchObject({
      dona: '',
      donaId: null,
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

  it('#3530/#3606: guarda as falas ao vivo por ligação e mantém depois do fim', () => {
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

    expect(ligacoes.falas.abc).toHaveLength(2);
  });
});

describe('espera e passar para colega (#3512)', () => {
  let ligacoes;
  beforeEach(() => {
    setActivePinia(createPinia());
    ligacoes = useLigacoesWahaStore();
  });

  const emLigacao = (id, mudancas = {}) => {
    ligacoes.tocou(toque(id, { espera: true, pode_passar: true }));
    ligacoes.mudar(id, { estado: ESTADOS.EM_LIGACAO, inicio: 1, ...mudancas });
    return ligacoes.ligacoes.find(l => l.id === id);
  };

  it('os botões só existem com o motor que anuncia a espera', () => {
    ligacoes.tocou(toque(1));
    ligacoes.tocou(toque(2, { espera: true, pode_passar: true }));

    expect(ligacoes.ligacoes.find(l => l.id === 1)).toMatchObject({
      espera: false,
      podePassar: false,
    });
    expect(ligacoes.ligacoes.find(l => l.id === 2)).toMatchObject({
      espera: true,
      podePassar: true,
    });
  });

  it('com o cliente na música, a ligação continua em curso com quem atendeu', () => {
    emLigacao(1, { estado: ESTADOS.EM_ESPERA });
    expect(ligacoes.emCurso?.id).toBe(1);
  });

  it('o cliente desligou na música: "desligou enquanto esperava"', () => {
    emLigacao(1, { estado: ESTADOS.EM_ESPERA });

    ligacoes.terminou({ id: 1, end_reason: 'hangup_remote', em_espera: true });

    expect(ligacoes.ligacoes[0].estado).toBe(ESTADOS.DESLIGOU_EM_ESPERA);
  });

  it('chegou: o cartão do colega toca com quem passou e a última mensagem', () => {
    ligacoes.passagem(
      toque(1, {
        tipo: 'chegou',
        de_nome: 'Marina Alves',
        modo: 'falar_antes',
        ultima_mensagem: { texto: 'Quero cotar', arquivo: null },
      })
    );

    expect(ligacoes.ligacoes[0]).toMatchObject({
      estado: ESTADOS.TOCANDO,
      passadaPor: 'Marina Alves',
      modoPassagem: 'falar_antes',
      ultimaMensagem: { texto: 'Quero cotar' },
    });
  });

  it('o colega não atendeu: quem passou volta ao cliente com a linha do motivo', () => {
    emLigacao(1, { estado: ESTADOS.PASSANDO, colega: 'Bruno Lima' });

    ligacoes.passagem({ id: 1, tipo: 'desfeita', motivo: 'nao_atendeu' });

    expect(ligacoes.ligacoes[0]).toMatchObject({
      estado: ESTADOS.EM_LIGACAO,
      avisoDeVolta: 'nao_atendeu',
      colega: 'Bruno Lima',
      emEsperaDesde: null,
    });
  });

  it('"Agora não" e "saiu" viram a mesma linha; cancelar não deixa linha', () => {
    emLigacao(1, { estado: ESTADOS.FALANDO_COM_COLEGA });
    ligacoes.passagem({ id: 1, tipo: 'desfeita', motivo: 'saiu' });
    expect(ligacoes.ligacoes[0].avisoDeVolta).toBe('agora_nao');

    ligacoes.mudar(1, { estado: ESTADOS.PASSANDO, avisoDeVolta: '' });
    ligacoes.passagem({ id: 1, tipo: 'desfeita', motivo: 'cancelou' });
    expect(ligacoes.ligacoes[0]).toMatchObject({
      estado: ESTADOS.EM_LIGACAO,
      avisoDeVolta: '',
    });
  });

  it('falar antes: o colega atendeu e quem passou conversa com ele', () => {
    emLigacao(1, { estado: ESTADOS.PASSANDO });

    ligacoes.passagem({ id: 1, tipo: 'falando', colega: 'Bruno Lima' });

    expect(ligacoes.ligacoes[0]).toMatchObject({
      estado: ESTADOS.FALANDO_COM_COLEGA,
      colega: 'Bruno Lima',
    });
  });

  it('passada: quem passou vê com quem ficou; quem recebeu fica com a ligação', () => {
    emLigacao(1, { estado: ESTADOS.PASSANDO });
    ligacoes.passagem({ id: 1, tipo: 'passada', colega: 'Bruno Lima' });
    expect(ligacoes.ligacoes[0]).toMatchObject({
      estado: ESTADOS.POR_COLEGA,
      passada: true,
      colega: 'Bruno Lima',
    });

    ligacoes.passagem(toque(2, { tipo: 'chegou', de_nome: 'Marina Alves' }));
    ligacoes.mudar(2, { estado: ESTADOS.FALANDO_COM_COLEGA });
    ligacoes.passagem({ id: 2, tipo: 'passada', colega: 'Bruno Lima' });
    expect(ligacoes.ligacoes[0]).toMatchObject({
      id: 2,
      estado: ESTADOS.EM_LIGACAO,
      passadaPor: '',
    });
  });

  it('do lado do colega, a passagem desfeita diz por quê', () => {
    ligacoes.passagem(toque(1, { tipo: 'chegou', de_nome: 'Marina Alves' }));
    ligacoes.passagem({ id: 1, tipo: 'desfeita', motivo: 'cancelou' });
    expect(ligacoes.ligacoes[0]).toMatchObject({
      estado: ESTADOS.PASSAGEM_DESFEITA,
      motivoDesfeita: 'voltou',
    });

    ligacoes.passagem(toque(2, { tipo: 'chegou', de_nome: 'Marina Alves' }));
    ligacoes.terminou({ id: 2, end_reason: 'hangup_remote', em_espera: true });
    expect(ligacoes.ligacoes[0]).toMatchObject({
      estado: ESTADOS.PASSAGEM_DESFEITA,
      motivoDesfeita: 'cliente_desligou',
    });
  });

  it('a troca falhou no motor: quem passou volta com a linha de "não deu"', () => {
    emLigacao(1, { estado: ESTADOS.FALANDO_COM_COLEGA, colega: 'Bruno Lima' });

    ligacoes.passagem({ id: 1, tipo: 'desfeita', motivo: 'falhou' });

    expect(ligacoes.ligacoes[0]).toMatchObject({
      estado: ESTADOS.EM_LIGACAO,
      avisoDeVolta: 'nao_deu',
    });
  });

  it('a passagem desfeita no meio da reconexão: o cartão volta para a ligação, não para a música', () => {
    emLigacao(1, {
      estado: ESTADOS.RECONECTANDO,
      voltaPara: ESTADOS.PASSANDO,
      emEsperaDesde: 1000,
    });

    ligacoes.passagem({ id: 1, tipo: 'desfeita', motivo: 'nao_atendeu' });

    expect(ligacoes.ligacoes[0]).toMatchObject({
      estado: ESTADOS.RECONECTANDO,
      voltaPara: ESTADOS.EM_LIGACAO,
      emEsperaDesde: null,
      avisoDeVolta: 'nao_atendeu',
    });
  });

  it('a resposta do "pôr em espera" se perdeu e o motor pôs: o cartão vai para a espera', () => {
    emLigacao(1, { esperaFalhou: true });

    ligacoes.passagem({
      id: 1,
      tipo: 'espera',
      em_espera_desde: 1_765_300_000,
    });

    expect(ligacoes.ligacoes[0]).toMatchObject({
      estado: ESTADOS.EM_ESPERA,
      emEsperaDesde: 1_765_300_000_000,
      esperaFalhou: false,
    });
  });

  it('aviso de espera feito antes da última mudança que o cartão conhece: não vale', () => {
    emLigacao(1, {
      estado: ESTADOS.EM_ESPERA,
      emEsperaDesde: 1000,
      esperaMudouEm: 1_765_300_010.5,
    });

    ligacoes.passagem({
      id: 1,
      tipo: 'espera',
      em_espera_desde: null,
      mudou_em: 1_765_300_000.1,
    });

    expect(ligacoes.ligacoes[0]).toMatchObject({
      estado: ESTADOS.EM_ESPERA,
      emEsperaDesde: 1000,
    });

    // Feito antes de qualquer mudança (sem `mudou_em`): também não vale.
    ligacoes.passagem({ id: 1, tipo: 'espera', em_espera_desde: null });
    expect(ligacoes.ligacoes[0].estado).toBe(ESTADOS.EM_ESPERA);
  });

  it('a ligação feita acabou com o cliente na música: "desligou enquanto esperava"', () => {
    emLigacao(1, { estado: ESTADOS.EM_ESPERA, saida: {} });

    ligacoes.terminou({ id: 1, end_reason: 'hangup_remote', em_espera: true });

    expect(ligacoes.ligacoes[0].estado).toBe(ESTADOS.DESLIGOU_EM_ESPERA);
  });

  it('a resposta do "voltar para o cliente" se perdeu e o motor voltou: o cartão sai da espera', () => {
    emLigacao(1, { estado: ESTADOS.EM_ESPERA, emEsperaDesde: 1000 });

    ligacoes.passagem({ id: 1, tipo: 'espera', em_espera_desde: null });

    expect(ligacoes.ligacoes[0]).toMatchObject({
      estado: ESTADOS.EM_LIGACAO,
      emEsperaDesde: null,
    });
  });

  it('a espera mudou no motor no meio da reconexão: o cartão volta para a espera quando o áudio abrir', () => {
    emLigacao(1, {
      estado: ESTADOS.RECONECTANDO,
      voltaPara: ESTADOS.EM_LIGACAO,
    });

    ligacoes.passagem({
      id: 1,
      tipo: 'espera',
      em_espera_desde: 1_765_300_000,
    });

    expect(ligacoes.ligacoes[0]).toMatchObject({
      estado: ESTADOS.RECONECTANDO,
      voltaPara: ESTADOS.EM_ESPERA,
    });
  });

  it('no resgate, outro colega atendeu: o cartão diz quem', () => {
    ligacoes.passagem(toque(1, { tipo: 'chegou', de_nome: 'Marina Alves' }));

    ligacoes.passagem({ id: 1, tipo: 'atendida', colega: 'Ana Souza' });

    expect(ligacoes.ligacoes[0]).toMatchObject({
      estado: ESTADOS.POR_COLEGA,
      colega: 'Ana Souza',
    });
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

describe('recarregou a página no meio da passagem (#3599)', () => {
  let ligacoes;
  beforeEach(() => {
    setActivePinia(createPinia());
    ligacoes = useLigacoesWahaStore();
  });

  it('quem passou no falar antes: volta para a conversa a dois, com o botão de passar para o colega', () => {
    ligacoes.retomar(
      toque(1, {
        started_at: 1700000000,
        em_espera_desde: 1700000100,
        passagem: {
          fase: 'falando',
          modo: 'falar_antes',
          colega: 'Bruno Lima',
          desde: 1700000100,
        },
      })
    );

    expect(ligacoes.emCurso).toMatchObject({
      estado: ESTADOS.RECONECTANDO,
      voltaPara: ESTADOS.FALANDO_COM_COLEGA,
      colega: 'Bruno Lima',
      modoPassagem: 'falar_antes',
    });
    // A reconexão segue o destino que a retomada deu, não a espera.
    expect(destinoDaReconexao(ligacoes.emCurso)).toBe(
      ESTADOS.FALANDO_COM_COLEGA
    );

    // O aviso de que a passagem aconteceu, chegando ainda na reconexão, vale.
    ligacoes.passagem({ id: 1, tipo: 'passada', colega: 'Bruno Lima' });
    expect(ligacoes.ligacoes[0]).toMatchObject({
      estado: ESTADOS.POR_COLEGA,
      passada: true,
    });
  });

  it('quem passou enquanto o colega ainda não atendeu: volta chamando, com a barra do toque de onde estava', () => {
    ligacoes.retomar(
      toque(1, {
        em_espera_desde: 1700000100,
        passagem: {
          fase: 'tocando',
          modo: 'direto',
          colega: 'Bruno Lima',
          desde: 1700000100,
        },
      })
    );

    expect(ligacoes.emCurso).toMatchObject({
      voltaPara: ESTADOS.PASSANDO,
      colega: 'Bruno Lima',
      passagemDesde: 1700000100000,
    });

    // O colega não atendeu: o cartão volta para a ligação quando o áudio abrir.
    ligacoes.passagem({ id: 1, tipo: 'desfeita', motivo: 'nao_atendeu' });
    expect(ligacoes.emCurso).toMatchObject({
      estado: ESTADOS.RECONECTANDO,
      voltaPara: ESTADOS.EM_LIGACAO,
      avisoDeVolta: 'nao_atendeu',
    });
  });

  it('o colega atende para o falar antes enquanto o áudio de quem passou ainda abre: vai para a conversa a dois', () => {
    ligacoes.retomar(
      toque(1, {
        passagem: {
          fase: 'conectando',
          modo: 'falar_antes',
          colega: 'Bruno Lima',
          desde: 1700000100,
        },
      })
    );

    ligacoes.passagem({ id: 1, tipo: 'falando', colega: 'Bruno Lima' });
    // Segue reconectando; o destino é que muda.
    expect(ligacoes.emCurso).toMatchObject({
      estado: ESTADOS.RECONECTANDO,
      voltaPara: ESTADOS.FALANDO_COM_COLEGA,
    });
    // O áudio abre: o cartão vai para a conversa a dois, não para o "chamando" que a retomada deu.
    expect(estadoAoAbrirOAudio(ligacoes.emCurso, ESTADOS.PASSANDO, true)).toBe(
      ESTADOS.FALANDO_COM_COLEGA
    );
  });

  it('o colega fica com a ligação enquanto o áudio de quem passou ainda abre: o cartão não volta para a passagem', () => {
    ligacoes.retomar(
      toque(1, {
        passagem: { fase: 'falando', modo: 'falar_antes', colega: 'Bruno' },
      })
    );
    ligacoes.passagem({ id: 1, tipo: 'passada', colega: 'Bruno' });

    expect(
      estadoAoAbrirOAudio(
        ligacoes.ligacoes[0],
        ESTADOS.FALANDO_COM_COLEGA,
        true
      )
    ).toBeNull();
    // Fora da reconexão (atender, receber), o destino de quem chamou vale.
    expect(
      estadoAoAbrirOAudio(
        { estado: ESTADOS.ABRINDO_MICROFONE },
        ESTADOS.EM_LIGACAO
      )
    ).toBe(ESTADOS.EM_LIGACAO);
  });

  it('sem passagem (ou do lado do colega, que não recebe uma): volta reconectando como antes', () => {
    ligacoes.retomar(toque(1, { em_espera_desde: 1700000100 }));

    expect(ligacoes.emCurso).toMatchObject({
      estado: ESTADOS.RECONECTANDO,
      voltaPara: '',
      colega: '',
    });
    expect(destinoDaReconexao(ligacoes.emCurso)).toBe(ESTADOS.EM_ESPERA);
  });
});
