// #3614 — "há 2 horas", "ontem", "há 3 dias": quanto tempo faz, no idioma do painel.
import { toLocaleTag } from 'dashboard/components-next/CampaignJourney/localeTag';

const MINUTO = 60;
const HORA = 60 * MINUTO;
const DIA = 24 * HORA;
const SEMANA = 7 * DIA;

const UNIDADES = [
  { ate: HORA, tamanho: MINUTO, unidade: 'minute' },
  { ate: DIA, tamanho: HORA, unidade: 'hour' },
  { ate: SEMANA, tamanho: DIA, unidade: 'day' },
  { ate: Infinity, tamanho: SEMANA, unidade: 'week' },
];

// `epoch` e `agora` em segundos.
export const haQuantoTempo = (epoch, { locale, agora }) => {
  if (!epoch) return '';
  const passou = Math.max(0, agora - epoch);
  const { tamanho, unidade } = UNIDADES.find(({ ate }) => passou < ate);
  const formato = new Intl.RelativeTimeFormat(toLocaleTag(locale), {
    numeric: 'auto',
  });
  return formato.format(-Math.floor(passou / tamanho), unidade);
};
