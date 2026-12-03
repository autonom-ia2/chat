// #3326 — desde quando o WhatsApp da caixa está fora: "Desde ontem, às 14h05" ou "Desde 12 de novembro, há 3 semanas".
// No fuso da conta, nunca no do aparelho.
import { toLocaleTag } from 'dashboard/components-next/CampaignJourney/localeTag';

const UM_DIA = 24 * 60 * 60 * 1000;
const DIAS_DA_SEMANA = 7;

const partes = (data, fuso, opcoes) =>
  Object.fromEntries(
    new Intl.DateTimeFormat('en-CA', { timeZone: fuso, ...opcoes })
      .formatToParts(data)
      .map(({ type, value }) => [type, value])
  );

// O dia no fuso, como data sem hora, para contar dias de calendário.
const dia = (data, fuso) => {
  const { year, month, day } = partes(data, fuso, {
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
  });
  return Date.UTC(Number(year), Number(month) - 1, Number(day));
};

export const desdeQuando = (epoch, { fuso, locale, t, agora = Date.now() }) => {
  if (!epoch) return '';
  const data = new Date(epoch * 1000);
  const { hour, minute } = partes(data, fuso, {
    hour: 'numeric',
    minute: '2-digit',
    hourCycle: 'h23',
  });
  const hora = t('CONVERSA_CANAL.WHATSAPP_CAIU.DESDE.HORA', {
    h: Number(hour),
    m: minute,
  });
  const dias = (dia(new Date(agora), fuso) - dia(data, fuso)) / UM_DIA;
  if (dias <= 0) return t('CONVERSA_CANAL.WHATSAPP_CAIU.DESDE.HOJE', { hora });
  if (dias === 1)
    return t('CONVERSA_CANAL.WHATSAPP_CAIU.DESDE.ONTEM', { hora });

  const diaLongo = new Intl.DateTimeFormat(toLocaleTag(locale), {
    timeZone: fuso,
    day: 'numeric',
    month: 'long',
  }).format(data);
  if (dias < DIAS_DA_SEMANA)
    return t('CONVERSA_CANAL.WHATSAPP_CAIU.DESDE.DIA', { dia: diaLongo, hora });

  const semanas = Math.floor(dias / DIAS_DA_SEMANA);
  return t(
    'CONVERSA_CANAL.WHATSAPP_CAIU.DESDE.SEMANAS',
    { dia: diaLongo, n: semanas },
    semanas
  );
};
