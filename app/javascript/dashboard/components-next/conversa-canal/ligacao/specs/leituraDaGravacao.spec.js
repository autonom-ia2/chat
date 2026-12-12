// #3508 — a leitura da gravação e do resumo da ligação, no cartão da conversa e na página Ligações.
import {
  quandoFoiALigacao,
  LINK_CREDITO_DA_OPENAI,
  destinoDaChave,
  gravacaoDaLigacao,
  linhaDaGravacao,
  nomeDeQuemAdministra,
  notaDaLigacao,
  problemaDaChaveNaLista,
  tempoDaFala,
} from '../ligacao';

const chamada = (gravacao, resumo, extras = {}) => ({
  recordingUrl: 'https://painel/ligacao.ogg',
  gravacao,
  resumo,
  ...extras,
});

describe('gravacaoDaLigacao', () => {
  it('sem gravação no registro, o cartão fica como antes', () => {
    expect(gravacaoDaLigacao({ recordingUrl: null })).toBeNull();
    expect(gravacaoDaLigacao(null)).toBeNull();
  });

  it('a caminho e atrasada (o motor marcou overdue), com a equipe avisada', () => {
    expect(
      gravacaoDaLigacao(chamada({ estado: 'a_caminho' }, null))
    ).toMatchObject({ estado: 'a_caminho', guardada: false, resumo: null });
    expect(
      gravacaoDaLigacao(
        chamada({ estado: 'a_caminho', atrasada: true, equipeAvisada: true })
      )
    ).toMatchObject({ estado: 'atrasada', avisada: true });
  });

  it('guardada sem o arquivo ainda no registro segue "a caminho"', () => {
    expect(
      gravacaoDaLigacao(
        chamada({ estado: 'pronta' }, null, { recordingUrl: null })
      )
    ).toMatchObject({ estado: 'a_caminho', guardada: false });
  });

  it('guardada sem estado do resumo é o resumo começando', () => {
    expect(gravacaoDaLigacao(chamada({ estado: 'pronta' }))).toMatchObject({
      guardada: true,
      resumo: 'fazendo',
    });
  });

  it('pronta com o resumo, as falas e a parada da parcial', () => {
    const falas = [{ t: 2, lado: 'atendente', texto: 'Olá' }];
    expect(
      gravacaoDaLigacao(
        chamada(
          { estado: 'parcial', parouEm: 340 },
          { estado: 'pronto', quis: 'Mudar o plano', combinado: 'Proposta' },
          { falas }
        )
      )
    ).toMatchObject({
      estado: 'parcial',
      parouEm: 340,
      resumo: 'pronto',
      quis: 'Mudar o plano',
      combinado: 'Proposta',
      falas,
    });
  });
});

describe('tempoDaFala', () => {
  it('minutos e segundos, e horas quando passa de uma', () => {
    expect(tempoDaFala(7)).toBe('0:07');
    expect(tempoDaFala(192)).toBe('3:12');
    expect(tempoDaFala(3725)).toBe('1:02:05');
    expect(tempoDaFala(undefined)).toBe('0:00');
  });
});

describe('nomeDeQuemAdministra', () => {
  it('o primeiro administrador, pelo nome que aparece no painel', () => {
    expect(
      nomeDeQuemAdministra([
        { role: 'agent', name: 'Marina' },
        { role: 'administrator', name: 'Ana', available_name: 'Ana Souza' },
      ])
    ).toBe('Ana Souza');
    expect(nomeDeQuemAdministra([])).toBe('');
  });
});

describe('notaDaLigacao', () => {
  it('nota vazia começa com o texto; nota escrita ganha o começo embaixo', () => {
    expect(notaDaLigacao('', 'Combinado: ')).toBe('Combinado: ');
    expect(notaDaLigacao('ligar amanhã  ', 'Combinado: ')).toBe(
      'ligar amanhã\n\nCombinado: '
    );
  });
});

describe('destinoDaChave', () => {
  it('sem crédito abre a cobrança da OpenAI', () => {
    expect(destinoDaChave('sem_credito', 42)).toEqual({
      link: LINK_CREDITO_DA_OPENAI,
    });
  });

  it('nos outros, a página da chave, que volta para onde a pessoa estava', () => {
    expect(destinoDaChave('sem_chave', 42).rota).toEqual({
      name: 'settings_applications_integration',
      params: { integration_id: 'crm_kanban_ai' },
      query: { voltar: '42' },
    });
    // A chave recusada leva o motivo: a página diz por que a pessoa está ali.
    expect(destinoDaChave('chave_invalida', null).rota.query).toEqual({
      motivo: 'chave_invalida',
    });
  });
});

describe('página Ligações', () => {
  const pronta = resumo => chamada({ estado: 'pronta' }, resumo);

  it('a faixa usa o problema da chave da ligação mais recente que parou', () => {
    expect(
      problemaDaChaveNaLista([
        pronta({ estado: 'pronto', quis: 'x' }),
        chamada({ estado: 'a_caminho' }),
        pronta({ estado: 'sem_credito' }),
        pronta({ estado: 'sem_chave' }),
      ])
    ).toBe('sem_credito');
    expect(problemaDaChaveNaLista([pronta({ estado: 'pronto' })])).toBeNull();
    expect(problemaDaChaveNaLista(undefined)).toBeNull();
  });

  it('a linha embaixo da ligação', () => {
    expect(
      linhaDaGravacao(
        pronta({ estado: 'pronto', quis: 'Mudar o plano', combinado: 'Sexta' })
      )
    ).toEqual({
      tipo: 'pronto',
      quis: 'Mudar o plano',
      motivo: false,
      combinado: 'Sexta',
    });
    expect(
      linhaDaGravacao(chamada({ estado: 'nao_gravada', equipeAvisada: true }))
    ).toEqual({ tipo: 'nao_gravada', avisada: true });
    expect(linhaDaGravacao(pronta({ estado: 'nao_deu' }))).toEqual({
      tipo: 'nao_deu',
    });
    expect(linhaDaGravacao(pronta({ estado: 'fazendo' }))).toEqual({
      tipo: 'fazendo',
    });
    expect(linhaDaGravacao(pronta({ estado: 'sem_resumo' }))).toEqual({
      tipo: 'sem_resumo',
    });
  });

  it('os problemas da chave e a ligação sem gravação não têm linha', () => {
    expect(linhaDaGravacao(pronta({ estado: 'chave_invalida' }))).toBeNull();
    expect(linhaDaGravacao({ recordingUrl: null })).toBeNull();
  });
});

describe('quandoFoiALigacao', () => {
  const agora = new Date(2026, 11, 9, 15, 0);
  const em = (...partes) => new Date(...partes).getTime() / 1000;

  it('hoje, a hora no jeito do idioma (24 h em pt_BR)', () => {
    expect(
      quandoFoiALigacao(em(2026, 11, 9, 13, 58), 'Ontem', 'pt_BR', agora)
    ).toBe('13:58');
    expect(
      quandoFoiALigacao(em(2026, 11, 9, 13, 58), 'Yesterday', 'en', agora)
    ).toMatch(/1:58/);
  });

  it('ontem, o rótulo; antes, o dia (e o ano se for de outro ano)', () => {
    expect(
      quandoFoiALigacao(em(2026, 11, 8, 9, 0), 'Ontem', 'pt_BR', agora)
    ).toBe('Ontem');
    expect(
      quandoFoiALigacao(em(2026, 10, 3, 9, 0), 'Ontem', 'pt_BR', agora)
    ).toMatch(/3/);
    expect(
      quandoFoiALigacao(em(2025, 10, 3, 9, 0), 'Ontem', 'pt_BR', agora)
    ).toMatch(/2025/);
  });
});
