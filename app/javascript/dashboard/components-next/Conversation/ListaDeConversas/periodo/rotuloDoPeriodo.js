// #3901 — o nome do período. No chip ("Última mensagem: …"): "hoje", "últimos 7 dias",
// "7/12 a 14/12", "só 7/12". Na frase da lista vazia ("… com mensagem …"): "hoje",
// "nos últimos 7 dias", "entre 7/12 e 14/12", "em 7/12".
import {
  PERIODO,
  diaCurto,
  intervaloDoPeriodo,
  periodoPersonalizado,
} from 'dashboard/helper/periodoDaUltimaMensagem';

const CHAVES = {
  [PERIODO.HOJE]: 'HOJE',
  [PERIODO.SETE]: 'SETE_DIAS',
  [PERIODO.TRINTA]: 'TRINTA_DIAS',
};

// forma: 'CHIP', 'FRASE' ou 'DE'.
export const rotuloDoPeriodo = (periodo, t, forma = 'CHIP') => {
  const base = `LISTA_DE_CONVERSAS.PERIODO.${forma}`;
  if (periodoPersonalizado(periodo)) {
    const { de, ate } = intervaloDoPeriodo(periodo);
    return de === ate
      ? t(`${base}.UM_DIA`, { dia: diaCurto(de) })
      : t(`${base}.ENTRE`, { de: diaCurto(de), ate: diaCurto(ate) });
  }
  return CHAVES[periodo] ? t(`${base}.${CHAVES[periodo]}`) : '';
};
