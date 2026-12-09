import {
  diasDaEquipe,
  horarioParaOServidor,
  horarioValido,
  resumoDoHorario,
} from '../../utils/horarioDaEquipe';

// #3505 — o horário da equipe do contratado: o padrão, a validade e o resumo da página.
const TEXTOS = {
  'H.NOME_DO_DIA.D0': 'domingo',
  'H.NOME_DO_DIA.D1': 'segunda',
  'H.NOME_DO_DIA.D2': 'terça',
  'H.NOME_DO_DIA.D3': 'quarta',
  'H.NOME_DO_DIA.D4': 'quinta',
  'H.NOME_DO_DIA.D5': 'sexta',
  'H.NOME_DO_DIA.D6': 'sábado',
  'H.DE_A': '{primeiro} a {ultimo}',
  'H.DOIS_DIAS': '{primeiro} e {ultimo}',
  'H.DAS_AS': 'das {abre} às {fecha}',
  'H.O_DIA_TODO': 'o dia todo',
  'H.GRUPO': '{dias}, {horas}',
  'H.TODOS_OS_DIAS': 'todos os dias',
};
const t = (chave, valores = {}) =>
  Object.entries(valores).reduce(
    (texto, [nome, valor]) => texto.replace(`{${nome}}`, valor),
    TEXTOS[chave]
  );

const comDias = mudancas =>
  horarioParaOServidor(
    diasDaEquipe().map(dia => ({ ...dia, ...(mudancas[dia.dia] || {}) }))
  );

describe('horarioDaEquipe (#3505)', () => {
  it('starts on weekdays, 09:00 to 18:00, when nothing is stored', () => {
    const dias = diasDaEquipe(undefined);
    expect(dias.filter(dia => dia.ligado).map(dia => dia.dia)).toEqual([
      1, 2, 3, 4, 5,
    ]);
    expect(dias[1]).toMatchObject({ abre: '09:00', fecha: '18:00' });
  });

  it('reads back what it sends', () => {
    const horario = comDias({
      6: { ligado: true, abre: '09:00', fecha: '12:00' },
    });
    expect(horarioParaOServidor(diasDaEquipe(horario))).toEqual(horario);
  });

  it('is valid with an open day and the closing after the opening', () => {
    expect(horarioValido(diasDaEquipe())).toBe(true);
    expect(
      horarioValido(diasDaEquipe().map(dia => ({ ...dia, ligado: false })))
    ).toBe(false);
    expect(
      horarioValido(
        diasDaEquipe().map(dia =>
          dia.dia === 1 ? { ...dia, abre: '18:00', fecha: '09:00' } : dia
        )
      )
    ).toBe(false);
  });

  it('summarizes consecutive days with the same hours', () => {
    const horario = comDias({
      6: { ligado: true, abre: '09:00', fecha: '12:00' },
    });
    expect(resumoDoHorario(t, 'H', horario)).toEqual([
      'segunda a sexta, das 09:00 às 18:00',
      'sábado, das 09:00 às 12:00',
    ]);
    const fimDeSemana = comDias({
      1: { ligado: false },
      2: { ligado: false },
      3: { ligado: false },
      4: { ligado: false },
      5: { ligado: false },
      6: { ligado: true, diaTodo: true },
      0: { ligado: true, diaTodo: true },
    });
    expect(resumoDoHorario(t, 'H', fimDeSemana)).toEqual([
      'sábado e domingo, o dia todo',
    ]);
    const semanaToda = comDias({
      6: { ligado: true },
      0: { ligado: true },
    });
    expect(resumoDoHorario(t, 'H', semanaToda)).toEqual([
      'todos os dias, das 09:00 às 18:00',
    ]);
  });

  it('is empty when nothing is stored', () => {
    expect(resumoDoHorario(t, 'H', undefined)).toEqual([]);
    expect(resumoDoHorario(t, 'H', [])).toEqual([]);
  });
});
