// #3419 — quando acaba o bloqueio que o WhatsApp pôs no número: "hoje, às 18h30", "amanhã, às 9h00" ou
// "sábado, 12 de dezembro, às 9h00"; depois de passar, também "ontem, às 15h00". No fuso da conta, nunca no do aparelho. Sem prazo, vazio: a tela diz que o WhatsApp não
// informou até quando.
import { toLocaleTag } from 'dashboard/components-next/CampaignJourney/localeTag';

const UM_DIA = 24 * 60 * 60 * 1000;

const partes = (data, fuso, opcoes) =>
  Object.fromEntries(
    new Intl.DateTimeFormat('en-CA', { timeZone: fuso, ...opcoes })
      .formatToParts(data)
      .map(({ type, value }) => [type, value])
  );

const dia = (data, fuso) => {
  const { year, month, day } = partes(data, fuso, {
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
  });
  return Date.UTC(Number(year), Number(month) - 1, Number(day));
};

export const quandoVolta = (epoch, { fuso, locale, t, agora = Date.now() }) => {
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
  // O prazo também é dito depois de passar ("acabava ontem, às 15h00").
  const dias = (dia(data, fuso) - dia(new Date(agora), fuso)) / UM_DIA;
  if (dias === 0)
    return t('CONVERSA_CANAL.WHATSAPP_BLOQUEADO.VOLTA.HOJE', { hora });
  if (dias === 1)
    return t('CONVERSA_CANAL.WHATSAPP_BLOQUEADO.VOLTA.AMANHA', { hora });
  if (dias === -1)
    return t('CONVERSA_CANAL.WHATSAPP_BLOQUEADO.VOLTA.ONTEM', { hora });

  const diaLongo = new Intl.DateTimeFormat(toLocaleTag(locale), {
    timeZone: fuso,
    weekday: 'long',
    day: 'numeric',
    month: 'long',
  }).format(data);
  return t('CONVERSA_CANAL.WHATSAPP_BLOQUEADO.VOLTA.DIA', {
    dia: diaLongo,
    hora,
  });
};
