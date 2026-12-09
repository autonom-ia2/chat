import {
  GAVETA,
  enderecoDoSite,
  estadoDaFonte,
  fecharFrase,
  gavetaDaAba,
  gavetaDaUrl,
  gavetasPermitidas,
  ehSuperAdmin,
  idiomaDoNavegador,
  chaveDoMotivo,
  estadoDeOperacao,
  podeMudarConversando,
  quandoDoAgente,
  quandoFoi,
  origemDaVolta,
} from '../../utils/pagina';
import { horarioDaCaixa } from '../../utils/horarios';

const t = (chave, params = {}) =>
  `${chave.split('.').pop()}(${Object.values(params).join('|')})`;

describe('regras da página do agente', () => {
  it('maps the old tabs to drawers, and tune/publish to the page itself', () => {
    expect(gavetaDaAba('test')).toBe(GAVETA.TESTAR);
    expect(gavetaDaAba('knowledge')).toBe(GAVETA.SABE);
    expect(gavetaDaAba('channels')).toBe(GAVETA.ONDE);
    expect(gavetaDaAba('performance')).toBe(GAVETA.CONVERSAS);
    expect(gavetaDaAba('tools')).toBe(GAVETA.FERRAMENTAS);
    expect(gavetaDaAba('tune')).toBeNull();
    expect(gavetaDaAba('publish')).toBeNull();
    expect(gavetaDaAba(undefined)).toBeNull();
  });

  // #1370 — a volta do assistente de páginas de agendamento reabre a agenda por `?gaveta=`.
  it('opens a drawer from ?gaveta=, only with a known name, and the old tab wins', () => {
    expect(gavetaDaUrl(undefined, 'agenda')).toBe(GAVETA.AGENDA);
    expect(gavetaDaUrl(undefined, 'sabe')).toBe(GAVETA.SABE);
    expect(gavetaDaUrl(undefined, 'qualquer')).toBeNull();
    expect(gavetaDaUrl(undefined, ['agenda'])).toBeNull();
    expect(gavetaDaUrl(undefined, undefined)).toBeNull();
    expect(gavetaDaUrl('knowledge', 'agenda')).toBe(GAVETA.SABE);
  });

  it('reads the quoting agent as answering or stopped, like any other', () => {
    const cotacao = extra => ({ agent_type: 'insurance_quote', ...extra });
    expect(estadoDeOperacao(cotacao({ status: 'active', enabled: true }))).toBe(
      'atendendo'
    );
    expect(estadoDeOperacao(cotacao({ status: 'paused', enabled: true }))).toBe(
      'parado'
    );
    expect(estadoDeOperacao({ status: 'active', enabled: false })).toBe(
      'parado'
    );
    expect(estadoDeOperacao({ status: 'draft' })).toBe('falta_terminar');
  });

  it('lets only guided agents change by chatting', () => {
    expect(podeMudarConversando({ mode: 'guided' })).toBe(true);
    expect(podeMudarConversando({ mode: 'manual' })).toBe(false);
    expect(podeMudarConversando({ agent_type: 'insurance_quote' })).toBe(false);
  });

  it('gives view-only seats only reading drawers', () => {
    expect(gavetasPermitidas({ mode: 'guided' }, false)).toEqual([
      GAVETA.TESTAR,
      GAVETA.SABE,
      GAVETA.VERSOES,
    ]);
  });

  // #3504: a Lia tem as gavetas da página base; a instrução e as versões continuam travadas.
  it('gives the quoting agent the drawers of the base page, never instructions or versions', () => {
    const cotacao = { agent_type: 'insurance_quote' };
    expect(gavetasPermitidas(cotacao, true, { cotacao: true })).toEqual([
      GAVETA.SABE,
      GAVETA.ONDE,
      GAVETA.VOLTAR,
      GAVETA.FOTO,
      GAVETA.COTACAO,
    ]);
    expect(gavetasPermitidas(cotacao, false)).toEqual([GAVETA.SABE]);
    // #3518: as escolhas da corretora só para quem também gerencia a Cotação (o PATCH pede `insurance_manage`).
    expect(gavetasPermitidas(cotacao, true)).not.toContain(GAVETA.COTACAO);
    // #3574: e a Cotação basta, sem o Editar em Agentes (o servidor aceita).
    expect(gavetasPermitidas(cotacao, false, { cotacao: true })).toEqual([
      GAVETA.SABE,
      GAVETA.COTACAO,
    ]);
  });

  // Regressão do piloto: a aba "Ferramentas" do painel antigo (SuperAdmin que gerencia, qualquer tipo
  // de agente) sumiu na página nova. Mesmo critério do AgentPanelPage.
  it('opens Tools only for a SuperAdmin who manages, on any kind of agent', () => {
    const sa = { superAdmin: true };
    const guiado = { mode: 'guided' };
    const cotacao = { agent_type: 'insurance_quote' };
    const interno = { actuation: 'internal' };
    expect(gavetasPermitidas(guiado, true, sa)).toContain(GAVETA.FERRAMENTAS);
    expect(gavetasPermitidas(interno, true, sa)).toContain(GAVETA.FERRAMENTAS);
    expect(gavetasPermitidas(cotacao, true, { ...sa, cotacao: true })).toEqual([
      GAVETA.SABE,
      GAVETA.ONDE,
      GAVETA.VOLTAR,
      GAVETA.FOTO,
      GAVETA.COTACAO,
      GAVETA.FERRAMENTAS,
    ]);
    expect(gavetasPermitidas(guiado, true)).not.toContain(GAVETA.FERRAMENTAS);
    expect(gavetasPermitidas(guiado, false, sa)).not.toContain(
      GAVETA.FERRAMENTAS
    );
    expect(gavetasPermitidas(cotacao, false, sa)).toEqual([GAVETA.SABE]);
    expect(ehSuperAdmin({ type: 'SuperAdmin' })).toBe(true);
    expect(ehSuperAdmin({ type: 'User' })).toBe(false);
    expect(ehSuperAdmin(null)).toBe(false);
  });

  // #1430: com a flag agente_ferramentas_delegadas, o administrador e quem tem a chave "Gerenciar ferramentas" abrem a
  // gaveta, mesmo sem Editar em Agentes. A Lia (cotação) fica de fora: a lista dela é fixa nesta fase.
  it('opens Tools for whoever holds the tools key, without Edit, except on the quoting agent', () => {
    const chave = { ferramentas: true };
    const guiado = { mode: 'guided' };
    const interno = { actuation: 'internal' };
    const cotacao = { agent_type: 'insurance_quote' };
    expect(gavetasPermitidas(guiado, false, chave)).toEqual([
      GAVETA.TESTAR,
      GAVETA.SABE,
      GAVETA.VERSOES,
      GAVETA.FERRAMENTAS,
    ]);
    expect(gavetasPermitidas(guiado, true, chave)).toContain(
      GAVETA.FERRAMENTAS
    );
    expect(gavetasPermitidas(interno, false, chave)).toContain(
      GAVETA.FERRAMENTAS
    );
    expect(gavetasPermitidas(cotacao, true, chave)).not.toContain(
      GAVETA.FERRAMENTAS
    );
    expect(gavetasPermitidas(cotacao, false, chave)).toEqual([GAVETA.SABE]);
  });

  it('opens the booking drawer only for managers, with the new booking on the account', () => {
    const comAgenda = { agendaNova: true };
    expect(gavetasPermitidas({ mode: 'guided' }, true, comAgenda)).toContain(
      GAVETA.AGENDA
    );
    expect(gavetasPermitidas({ mode: 'guided' }, true)).not.toContain(
      GAVETA.AGENDA
    );
    expect(gavetasPermitidas({ mode: 'guided' }, false, comAgenda)).toEqual([
      GAVETA.TESTAR,
      GAVETA.SABE,
      GAVETA.VERSOES,
    ]);
    expect(
      gavetasPermitidas({ agent_type: 'insurance_quote' }, true, comAgenda)
    ).toContain(GAVETA.AGENDA);
  });

  it('has no where-and-when for an internal agent', () => {
    const permitidas = gavetasPermitidas({ actuation: 'internal' }, true);
    expect(permitidas).not.toContain(GAVETA.ONDE);
    expect(permitidas).not.toContain(GAVETA.VOLTAR);
    expect(permitidas).toContain(GAVETA.INSTRUCOES);
  });

  it('reads the response window with "always" as default', () => {
    expect(
      quandoDoAgente({ config: { response_window: 'business_hours' } })
    ).toBe('business_hours');
    expect(quandoDoAgente({ config: {} })).toBe('always');
    expect(quandoDoAgente(null)).toBe('always');
  });

  it.each([
    ['www.sualoja.com.br', 'https://www.sualoja.com.br/'],
    ['https://loja.com/cardapio', 'https://loja.com/cardapio'],
    ['  loja.com  ', 'https://loja.com/'],
  ])('accepts the website %s', (valor, esperado) => {
    expect(enderecoDoSite(valor)).toBe(esperado);
  });

  it.each(['', 'loja', 'minha loja.com', 'loja.', 'ftp://loja.com'])(
    'refuses the website "%s"',
    valor => {
      expect(enderecoDoSite(valor)).toBeNull();
    }
  );

  it('says reading, ready or could not read, never a score', () => {
    expect(estadoDaFonte({ status: 'processing' })).toBe('lendo');
    expect(estadoDaFonte({ status: 'pending' })).toBe('lendo');
    expect(
      estadoDaFonte({ status: 'ready', review: { status: 'accepted' } })
    ).toBe('pronto');
    expect(estadoDaFonte({ status: 'ready', review: { status: null } })).toBe(
      'pronto'
    );
    expect(estadoDaFonte({ status: 'failed' })).toBe('falha');
    expect(
      estadoDaFonte({ status: 'ready', review: { status: 'needs_resend' } })
    ).toBe('falha');
  });

  it('names each version reason and nothing else', () => {
    expect(chaveDoMotivo('kb_refresh')).toBe('KB_REFRESH');
    expect(chaveDoMotivo('manual_edit')).toBe('MANUAL_EDIT');
    expect(chaveDoMotivo('rollback')).toBe('ROLLBACK');
    // #1428 — criar e ajustar conversando são a mesma frase; a versão base (o estado de antes) não tem frase.
    expect(chaveDoMotivo('builder_create')).toBe('BUILDER');
    expect(chaveDoMotivo('builder_adjust')).toBe('BUILDER');
    expect(chaveDoMotivo('base')).toBeNull();
    expect(chaveDoMotivo('antes_de_voltar')).toBeNull();
    expect(chaveDoMotivo('outro')).toBeNull();
  });

  it('closes a sentence for the wrong-answer draft', () => {
    expect(fecharFrase('Vocês abrem no sábado?')).toBe(
      'Vocês abrem no sábado?'
    );
    expect(fecharFrase(' Abrimos ')).toBe('Abrimos.');
    expect(fecharFrase('')).toBe('');
  });

  it('turns the i18n locale into a browser locale', () => {
    expect(idiomaDoNavegador('pt_BR')).toBe('pt-BR');
    expect(idiomaDoNavegador('en')).toBe('en');
  });
});

describe('horário da caixa', () => {
  const dia = (d, extra = {}) => ({
    day_of_week: d,
    closed_all_day: false,
    open_all_day: false,
    open_hour: 9,
    open_minutes: 0,
    close_hour: 18,
    close_minutes: 0,
    ...extra,
  });

  it('is null when the inbox has no business hours on', () => {
    expect(horarioDaCaixa({ working_hours_enabled: false }, t)).toBeNull();
    expect(
      horarioDaCaixa(
        {
          working_hours_enabled: true,
          working_hours: [dia(1, { closed_all_day: true })],
        },
        t
      )
    ).toBeNull();
  });

  it('groups weekdays with the same hours into a range', () => {
    const texto = horarioDaCaixa(
      {
        working_hours_enabled: true,
        working_hours: [
          dia(0, { closed_all_day: true }),
          dia(1),
          dia(2),
          dia(3),
          dia(4),
          dia(5),
          dia(6, { close_hour: 13, open_minutes: 30 }),
        ],
      },
      t
    );
    expect(texto).toBe(
      'DIAS_E_HORAS(INTERVALO_DIAS(D1()|D5())|HORA(9)|HORA(18)); DIAS_E_HORAS(D6()|HORA_MINUTO(9|30)|HORA(13))'
    );
  });

  it('says all day', () => {
    const texto = horarioDaCaixa(
      {
        working_hours_enabled: true,
        working_hours: [dia(6, { open_all_day: true })],
      },
      t
    );
    expect(texto).toBe('DIA_TODO(D6())');
  });
});

describe('#1369 — quando foi e de onde veio', () => {
  // Segunda, 12/10/2026, 15h (hora local).
  const AGORA = new Date(2026, 9, 12, 15, 0);
  const segundos = data => Math.floor(data.getTime() / 1000);
  const comDia = { weekday: 'short', hour: '2-digit', minute: '2-digit' };
  const comData = {
    day: 'numeric',
    month: 'short',
    hour: '2-digit',
    minute: '2-digit',
  };

  it('uses the weekday inside the last 7 days and the date before that', () => {
    const hoje = new Date(2026, 9, 12, 9, 30);
    const seisDiasAtras = new Date(2026, 9, 6, 0, 5);
    const seteDiasAtras = new Date(2026, 9, 5, 23, 50);
    expect(quandoFoi(segundos(hoje), 'pt-BR', AGORA)).toBe(
      hoje.toLocaleString('pt-BR', comDia)
    );
    expect(quandoFoi(segundos(seisDiasAtras), 'pt-BR', AGORA)).toBe(
      seisDiasAtras.toLocaleString('pt-BR', comDia)
    );
    expect(quandoFoi(segundos(seteDiasAtras), 'pt-BR', AGORA)).toBe(
      seteDiasAtras.toLocaleString('pt-BR', comData)
    );
  });

  it('dates a rollback only when exactly one earlier version has the same text', () => {
    const versoes = [
      { id: 5, reason: 'rollback', instruction_hash: 'a' },
      { id: 4, reason: 'kb_refresh', instruction_hash: 'b' },
      { id: 3, reason: 'rollback', instruction_hash: 'a' },
      { id: 2, reason: 'manual_edit', instruction_hash: 'c' },
      { id: 1, reason: 'manual_edit', instruction_hash: 'a' },
    ];
    // Duas versões anteriores com o texto "a": não dá para saber qual foi escolhida.
    expect(origemDaVolta(versoes[0], versoes)).toBeNull();
    expect(origemDaVolta(versoes[2], versoes)).toBe(versoes[4]);
    expect(origemDaVolta(versoes[1], versoes)).toBeNull();
    expect(
      origemDaVolta({ id: 9, reason: 'rollback', instruction_hash: 'z' }, [])
    ).toBeNull();
  });

  it('uses the version the rollback recorded, even when the text repeats (#1428)', () => {
    const versoes = [
      { id: 5, reason: 'rollback', instruction_hash: 'a', voltou_para: 1 },
      { id: 4, reason: 'base', instruction_hash: 'a' },
      { id: 1, reason: 'builder_adjust', instruction_hash: 'a' },
    ];
    expect(origemDaVolta(versoes[0], versoes)).toBe(versoes[2]);
    // A versão de destino já saiu da lista: a frase genérica.
    expect(
      origemDaVolta({ ...versoes[0], voltou_para: 99 }, versoes)
    ).toBeNull();
  });
});
