// #3326 — o período em palavras: "20 de outubro a 30 de novembro" e "20 de outubro, às 14h05". No fuso da conta.
import { toLocaleTag } from 'dashboard/components-next/CampaignJourney/localeTag';

const CHAVE = 'CONVERSA_CANAL.TRAZER_CONVERSAS.PERIODO';

// Em português, o dia 1 se escreve "1º".
export const dia = (epoch, { fuso, locale }) =>
  new Intl.DateTimeFormat(toLocaleTag(locale), {
    timeZone: fuso,
    day: 'numeric',
    month: 'long',
  })
    .formatToParts(new Date(epoch * 1000))
    .map(({ type, value }) =>
      type === 'day' && value === '1' && toLocaleTag(locale).startsWith('pt')
        ? '1º'
        : value
    )
    .join('');

const hora = (epoch, { fuso, t }) => {
  const partes = Object.fromEntries(
    new Intl.DateTimeFormat('en-CA', {
      timeZone: fuso,
      hour: 'numeric',
      minute: '2-digit',
      hourCycle: 'h23',
    })
      .formatToParts(new Date(epoch * 1000))
      .map(({ type, value }) => [type, value])
  );
  return t('CONVERSA_CANAL.WHATSAPP_CAIU.DESDE.HORA', {
    h: Number(partes.hour),
    m: partes.minute,
  });
};

const diaEHora = (epoch, opcoes) =>
  opcoes.t(`${CHAVE}.DIA_E_HORA`, {
    dia: dia(epoch, opcoes),
    hora: hora(epoch, opcoes),
  });

// Sem fim: vai até agora.
export const periodoCurto = ({ de, ate }, opcoes) =>
  ate
    ? opcoes.t(`${CHAVE}.ENTRE`, {
        de: dia(de, opcoes),
        ate: dia(ate, opcoes),
      })
    : opcoes.t(`${CHAVE}.ATE_AGORA`, { de: dia(de, opcoes) });

export const periodoCompleto = ({ de, ate }, opcoes) =>
  ate
    ? opcoes.t(`${CHAVE}.COMPLETO`, {
        de: diaEHora(de, opcoes),
        ate: diaEHora(ate, opcoes),
      })
    : opcoes.t(`${CHAVE}.DESDE`, { de: dia(de, opcoes) });
