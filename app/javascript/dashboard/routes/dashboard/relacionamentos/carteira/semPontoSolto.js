// "Auto · Seguradora · Bem": o ponto nunca começa uma linha.
const ESPACO_QUE_NAO_QUEBRA = '\u00a0';

export const semPontoSolto = texto =>
  String(texto ?? '').replaceAll(' ·', `${ESPACO_QUE_NAO_QUEBRA}·`);
