// AAAA-MM-DD é um dia, sem hora: montado no fuso do aparelho, ele não escorrega para a véspera.
export const dataPorExtenso = (dia, idioma) => {
  const [ano, mes, numero] = dia.split('-').map(Number);
  return new Intl.DateTimeFormat(idioma, {
    day: 'numeric',
    month: 'long',
    year: 'numeric',
  }).format(new Date(ano, mes - 1, numero));
};

export const soDigitos = texto =>
  [...String(texto)].filter(letra => letra >= '0' && letra <= '9').join('');

// "14031985" -> "14/03/1985", enquanto a pessoa digita.
export const comBarras = digitos =>
  [digitos.slice(0, 2), digitos.slice(2, 4), digitos.slice(4, 8)]
    .filter(Boolean)
    .join('/');

// "14031985" -> "1985-03-14". null quando a data não existe ou ainda não chegou.
export const paraIso = digitos => {
  if (digitos.length !== 8) return null;
  const [dia, mes, ano] = [
    digitos.slice(0, 2),
    digitos.slice(2, 4),
    digitos.slice(4),
  ];
  const data = new Date(Number(ano), Number(mes) - 1, Number(dia));
  const existe =
    data.getFullYear() === Number(ano) &&
    data.getMonth() === Number(mes) - 1 &&
    data.getDate() === Number(dia);
  return existe && data <= new Date() ? `${ano}-${mes}-${dia}` : null;
};
