// O horário da empresa em linhas de leitura (#4087): dias seguidos com o mesmo
// horário viram uma linha só, de segunda a domingo.
const ORDEM = [1, 2, 3, 4, 5, 6, 0];
const DIA_INTEIRO = 24 * 60;

const minutos = texto => {
  const [horas, resto] = String(texto || '0:0')
    .split(':')
    .map(Number);
  return horas * 60 + resto;
};

const igual = (a, b) =>
  a.fechado === b.fechado &&
  (a.fechado || (a.abre === b.abre && a.fecha === b.fecha));

export const linhasDaSemana = dias =>
  ORDEM.map(numero => dias.find(({ dia }) => dia === numero))
    .filter(Boolean)
    .reduce((linhas, dia) => {
      const ultima = linhas[linhas.length - 1];
      if (ultima && igual(ultima, dia)) ultima.ate = dia.dia;
      else linhas.push({ ...dia, de: dia.dia, ate: dia.dia });
      return linhas;
    }, []);

// Onde a barra do dia começa e quanto ela ocupa.
export const barra = ({ fechado, abre, fecha }) => {
  if (fechado) return { left: '0%', width: '0%' };
  const inicio = minutos(abre);
  // Quem fecha de madrugada vai até o fim do dia.
  const fim = minutos(fecha) > inicio ? minutos(fecha) : DIA_INTEIRO;
  return {
    left: `${(inicio / DIA_INTEIRO) * 100}%`,
    width: `${((fim - inicio) / DIA_INTEIRO) * 100}%`,
  };
};

export const partesDaHora = texto => {
  const [h, m] = String(texto).split(':');
  return { h: Number(h), m };
};
