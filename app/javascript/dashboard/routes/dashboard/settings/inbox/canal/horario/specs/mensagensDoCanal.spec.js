import {
  JEITO_DA_PESQUISA,
  SITUACAO_DO_MODELO,
  copiarHorario,
  diasParaCopiar,
  fraseDoAgente,
  jeitoDaPesquisa,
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
});
