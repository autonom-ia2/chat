import { barra, linhasDaSemana, partesDaHora } from '../semana';

const aberto = (dia, abre = '08:00', fecha = '18:00') => ({
  dia,
  fechado: false,
  abre,
  fecha,
});

describe('semana', () => {
  it('junta os dias seguidos com o mesmo horário, de segunda a domingo', () => {
    const linhas = linhasDaSemana([
      { dia: 0, fechado: true },
      ...[1, 2, 3, 4, 5].map(dia => aberto(dia)),
      aberto(6, '08:00', '12:00'),
    ]);

    expect(linhas.map(({ de, ate }) => [de, ate])).toEqual([
      [1, 5],
      [6, 6],
      [0, 0],
    ]);
  });

  it('desenha a barra no lugar do dia em que a empresa abre', () => {
    expect(barra(aberto(1, '06:00', '18:00'))).toEqual({
      left: '25%',
      width: '50%',
    });
    expect(barra(aberto(1, '18:00', '01:00')).width).toBe('25%');
    expect(barra({ fechado: true }).width).toBe('0%');
  });

  it('separa hora e minuto', () => {
    expect(partesDaHora('08:30')).toEqual({ h: 8, m: '30' });
  });
});
