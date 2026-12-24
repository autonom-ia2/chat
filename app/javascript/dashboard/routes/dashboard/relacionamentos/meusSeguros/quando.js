const MS_POR_SEGUNDO = 1000;
const diaDe = data =>
  new Date(data.getFullYear(), data.getMonth(), data.getDate()).getTime();

// Quando o link saiu ou foi aberto: "hoje, 14:32", "ontem, 14:32", "em 3 de
// dezembro". Devolve a chave do texto e o valor dela.
export const quandoFoi = (segundos, idioma, agora = new Date()) => {
  const data = new Date(segundos * MS_POR_SEGUNDO);
  const ontem = new Date(
    agora.getFullYear(),
    agora.getMonth(),
    agora.getDate() - 1
  );
  const hora = new Intl.DateTimeFormat(idioma, {
    hour: '2-digit',
    minute: '2-digit',
  }).format(data);
  if (diaDe(data) === diaDe(agora)) return ['HOJE', { hora }];
  if (diaDe(data) === ontem.getTime()) return ['ONTEM', { hora }];
  const doAno = data.getFullYear() === agora.getFullYear();
  const dia = new Intl.DateTimeFormat(idioma, {
    day: 'numeric',
    month: 'long',
    ...(!doAno && { year: 'numeric' }),
  }).format(data);
  return ['DIA', { data: dia }];
};
