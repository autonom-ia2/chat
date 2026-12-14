import {
  ATALHO,
  JEITO_DA_PESQUISA,
  atalhoDoHorario,
  diasDoAtalho,
  gruposDoHorario,
  horaCurta,
  SITUACAO_DO_MODELO,
  copiarHorario,
  diasParaCopiar,
  fraseDoAgente,
  jeitoDaPesquisa,
  motivoDaRecusa,
  situacaoDoModelo,
} from '../mensagensDoCanal';

const dia = (numero, ligado, abre = '09:00', fecha = '18:00') => ({
  dia: numero,
  ligado,
  diaTodo: false,
  abre,
  fecha,
});

describe('mensagensDoCanal', () => {
  it('diz como cada canal mostra a pesquisa', () => {
    expect(jeitoDaPesquisa({ channel_type: 'Channel::WebWidget' })).toBe(
      JEITO_DA_PESQUISA.SITE
    );
    expect(jeitoDaPesquisa({ channel_type: 'Channel::Whatsapp' })).toBe(
      JEITO_DA_PESQUISA.MODELO
    );
    expect(
      jeitoDaPesquisa({
        channel_type: 'Channel::TwilioSms',
        medium: 'whatsapp',
      })
    ).toBe(JEITO_DA_PESQUISA.MODELO);
    expect(
      jeitoDaPesquisa({ channel_type: 'Channel::TwilioSms', medium: 'sms' })
    ).toBe(JEITO_DA_PESQUISA.LINK);
    expect(jeitoDaPesquisa({ channel_type: 'Channel::Api' })).toBe(
      JEITO_DA_PESQUISA.LINK
    );
  });

  it('lê a situação do modelo na Meta', () => {
    expect(situacaoDoModelo({ template_exists: false })).toBe(
      SITUACAO_DO_MODELO.SEM_MODELO
    );
    expect(
      situacaoDoModelo({ template_exists: true, status: 'approved' })
    ).toBe(SITUACAO_DO_MODELO.APROVADO);
    expect(
      situacaoDoModelo({ template_exists: true, status: 'REJECTED' })
    ).toBe(SITUACAO_DO_MODELO.RECUSADO);
    expect(situacaoDoModelo({ template_exists: true, status: 'PENDING' })).toBe(
      SITUACAO_DO_MODELO.EM_ANALISE
    );
  });

  it('traduz o "Quando atende" do agente', () => {
    expect(fraseDoAgente('always')).toBe('SEMPRE');
    expect(fraseDoAgente('business_hours')).toBe('NO_HORARIO');
    expect(fraseDoAgente(null)).toBeNull();
  });

  it('copia o horário do primeiro dia aberto só para os outros dias abertos', () => {
    const dias = [
      dia(0, false),
      dia(1, true, '08:00', '17:00'),
      dia(2, true),
      dia(3, true, '08:00', '17:00'),
      dia(6, false),
    ];
    expect(diasParaCopiar(dias).map(({ dia: d }) => d)).toEqual([2]);
    const copiados = copiarHorario(dias);
    expect(copiados[2]).toMatchObject({ abre: '08:00', fecha: '17:00' });
    expect(copiados[0]).toEqual(dias[0]);
    expect(diasParaCopiar(copiados)).toEqual([]);
  });

  it('acha o atalho que descreve o horário gravado', () => {
    const semana = abertos =>
      [0, 1, 2, 3, 4, 5, 6].map(n => dia(n, abertos.includes(n)));
    expect(atalhoDoHorario(semana([1, 2, 3, 4, 5]), true)).toBe(
      ATALHO.COMERCIAL
    );
    expect(atalhoDoHorario(semana([0, 1, 2, 3, 4, 5, 6]), true)).toBe(
      ATALHO.TODOS
    );
    expect(atalhoDoHorario(semana([1, 2, 3, 4, 5, 6]), true)).toBe(
      ATALHO.PERSONALIZAR
    );
    expect(atalhoDoHorario(semana([1, 2, 3, 4, 5]), false)).toBe(ATALHO.H24);
    const todoDia = semana([0, 1, 2, 3, 4, 5, 6]).map(d => ({
      ...d,
      diaTodo: true,
    }));
    expect(atalhoDoHorario(todoDia, true)).toBe(ATALHO.H24);
    const outraHora = semana([1, 2, 3, 4, 5]).map(d =>
      d.dia === 1 ? { ...d, abre: '08:00' } : d
    );
    expect(atalhoDoHorario(outraHora, true)).toBe(ATALHO.PERSONALIZAR);
  });

  it('o atalho mantém as horas que a pessoa já usa', () => {
    const dias = [0, 1, 2, 3, 4, 5, 6].map(n =>
      dia(n, n === 2, '08:00', '17:30')
    );
    const todos = diasDoAtalho(dias, ATALHO.TODOS);
    expect(
      todos.every(d => d.ligado && d.abre === '08:00' && d.fecha === '17:30')
    ).toBe(true);
    const comercial = diasDoAtalho(dias, ATALHO.COMERCIAL);
    expect(comercial.filter(d => d.ligado).map(d => d.dia)).toEqual([
      1, 2, 3, 4, 5,
    ]);
    // Sem nenhum dia com hora, 9h às 18h.
    const vazio = diasDoAtalho(
      [0, 1, 2, 3, 4, 5, 6].map(n => dia(n, false, '07:00')),
      ATALHO.COMERCIAL
    );
    expect(vazio[1]).toMatchObject({
      ligado: true,
      abre: '09:00',
      fecha: '18:00',
    });
  });

  it('junta os dias seguidos de mesmo jeito, de segunda a domingo', () => {
    const dias = [0, 1, 2, 3, 4, 5, 6].map(n => dia(n, n !== 0));
    expect(gruposDoHorario(dias).map(g => [g.jeito, g.dias])).toEqual([
      ['09:00-18:00', [1, 2, 3, 4, 5, 6]],
      ['fechado', [0]],
    ]);
    expect(horaCurta('09:00')).toBe('9h');
    expect(horaCurta('18:30')).toBe('18h30');
  });
});

// #3770: código da Meta vira a chave do texto leigo; frase da Twilio aparece como veio; código desconhecido, nada.
describe('motivoDaRecusa', () => {
  it.each([
    ['PROMOTIONAL', { chave: 'DIVULGACAO' }],
    ['incorrect_category', { chave: 'DIVULGACAO' }],
    ['TAG_CONTENT_MISMATCH', { chave: 'DIVULGACAO' }],
    ['SCAM', { chave: 'CONTEUDO' }],
    ['ABUSIVE_CONTENT', { chave: 'CONTEUDO' }],
    ['INVALID_FORMAT', { chave: 'FORMATO' }],
    [
      'The template has invalid content',
      { palavras: 'The template has invalid content' },
    ],
    ['NEW_META_CODE', null],
    ['', null],
    [undefined, null],
  ])('%s', (motivo, esperado) => {
    expect(motivoDaRecusa({ rejected_reason: motivo })).toEqual(esperado);
  });
});
