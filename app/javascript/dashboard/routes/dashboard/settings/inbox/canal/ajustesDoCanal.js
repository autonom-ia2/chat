// #3669 — o que a parte "Mais ajustes" mostra para cada tipo de canal. As regras são as da aba "Configurações" de sempre
// (Settings.vue), escritas aqui uma vez só para a tela nova e para o teste.
import { INBOX_TYPES, ehWhatsappDoCelular } from 'dashboard/helper/inbox';

// "Quando o cliente escreve de novo" (lock_to_single_conversation) só vale nestes canais. Chat do site e e-mail têm
// regra própria.
const ESCREVE_DE_NOVO = [
  INBOX_TYPES.SMS,
  INBOX_TYPES.WHATSAPP,
  INBOX_TYPES.FB,
  INBOX_TYPES.API,
  INBOX_TYPES.INSTAGRAM,
  INBOX_TYPES.LINE,
  INBOX_TYPES.TIKTOK,
  INBOX_TYPES.TELEGRAM,
];

// Onde o cliente vê um nome que não é o deste canal: a frase de ajuda do campo "Nome do canal" diz qual.
const tipoDoNome = caixa => {
  const tipo = caixa.channel_type;
  if (ehWhatsappDoCelular(caixa)) return 'WHATSAPP';
  if (tipo === INBOX_TYPES.WHATSAPP) return 'OFICIAL';
  if (tipo === INBOX_TYPES.TWILIO && caixa.medium === 'whatsapp')
    return 'WHATSAPP';
  if (tipo === INBOX_TYPES.WEB) return 'SITE';
  if (tipo === INBOX_TYPES.EMAIL) return 'EMAIL';
  if (tipo === INBOX_TYPES.INSTAGRAM) return 'INSTAGRAM';
  if (tipo === INBOX_TYPES.FB) return 'FACEBOOK';
  if (tipo === INBOX_TYPES.TELEGRAM) return 'TELEGRAM';
  return 'OUTRO';
};

export const ajustesDoCanal = caixa => {
  const tipo = caixa?.channel_type;
  const twilio = tipo === INBOX_TYPES.TWILIO;
  return {
    tipoDoNome: tipoDoNome(caixa || {}),
    escreveDeNovo:
      ESCREVE_DE_NOVO.includes(tipo) ||
      (twilio && ['sms', 'whatsapp'].includes(caixa.medium)),
    // O nome que vai no "De:" do e-mail e no balão do chat do site.
    nomeNasRespostas: [INBOX_TYPES.WEB, INBOX_TYPES.EMAIL].includes(tipo),
    // A central de ajuda ligada à caixa só aparece no chat do site (o servidor só a lê na configuração do chat).
    centralDeAjuda: tipo === INBOX_TYPES.WEB,
    // Endereço que recebe as mensagens e o segredo: só a API de sempre. O WhatsApp do celular também é uma API, mas o
    // conector cuida disso e a tela não mostra (#3325).
    apiDeSempre: tipo === INBOX_TYPES.API && !caixa.waha_provider,
    doCelular: ehWhatsappDoCelular(caixa),
  };
};
