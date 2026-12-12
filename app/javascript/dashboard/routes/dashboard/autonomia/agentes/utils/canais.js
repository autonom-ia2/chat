import { INBOX_TYPES } from 'dashboard/helper/inbox';
import { ehContratado } from './pagina';

// #1181 — leitura das caixas da L2 para a escolha de onde atender.
// Uma caixa pode estar livre (occupied_by null), com um agente nativo ({kind:'agent'}) ou com outro
// sistema ({kind:'external'}, ex.: bot de webhook). A caixa que já é deste agente conta como livre.
export const TIPO_CANAL = {
  LIVRE: 'livre',
  OCUPADO: 'ocupado',
  EXTERNO: 'externo',
};

export const tipoDoCanal = (canal, agenteId) => {
  const dono = canal?.occupied_by;
  if (!dono) return TIPO_CANAL.LIVRE;
  if (dono.kind === 'external') return TIPO_CANAL.EXTERNO;
  if (dono.agent_id === agenteId) return TIPO_CANAL.LIVRE;
  return TIPO_CANAL.OCUPADO;
};

// O que o useComecarAAtender precisa para trocar quem está na caixa escolhida, ou null.
export const trocaNoCanal = (canais, inboxId, agenteId) => {
  const canal = (canais || []).find(item => item.inbox_id === inboxId);
  if (tipoDoCanal(canal, agenteId) !== TIPO_CANAL.OCUPADO) return null;
  return {
    agenteId: canal.occupied_by.agent_id,
    nome: canal.occupied_by.agent_name,
    canal: canal.name,
    // #1366: sair da última caixa para o antigo (a tela avisa); se a troca falhar, ele volta ligado só se atendia.
    atendia: canal.occupied_by.operating === true,
    ultimaCaixa: canal.occupied_by.caixas === 1,
  };
};

// #3785 — o peso de cada caixa na lista de onde atende: o WhatsApp livre primeiro (é onde o cliente está, e o topo do
// Agente de Cotação diz "escolha o WhatsApp"), depois as outras livres, as que já têm outro agente (dá para trocar) e,
// por último, as que não dá para escolher (robô de outro sistema, ou caixa fora do alcance de quem pede).
// WhatsApp pelo `canal` da leitura das caixas (a Channel::Api da WAHA é WhatsApp), ou pelo tipo da caixa.
export const ehWhatsApp = canal =>
  canal?.canal === 'whatsapp' || canal?.channel_type === INBOX_TYPES.WHATSAPP;

export const PESO_DO_CANAL = {
  WHATSAPP_LIVRE: 0,
  LIVRE: 1,
  OCUPADO: 2,
  BLOQUEADO: 3,
};

export const pesoDoCanal = (canal, agenteId) => {
  if (canal.alcanca === false) return PESO_DO_CANAL.BLOQUEADO;
  const tipo = tipoDoCanal(canal, agenteId);
  if (tipo === TIPO_CANAL.EXTERNO) return PESO_DO_CANAL.BLOQUEADO;
  if (tipo === TIPO_CANAL.OCUPADO) return PESO_DO_CANAL.OCUPADO;
  return ehWhatsApp(canal) ? PESO_DO_CANAL.WHATSAPP_LIVRE : PESO_DO_CANAL.LIVRE;
};

// A ordem da lista (o sort é estável: dentro do mesmo peso, fica a ordem do servidor, por nome).
export const ordenarCanais = (canais, agenteId) =>
  [...(canais || [])].sort(
    (a, b) => pesoDoCanal(a, agenteId) - pesoDoCanal(b, agenteId)
  );

export const whatsAppsLivres = (canais, agenteId) =>
  (canais || []).filter(
    canal => pesoDoCanal(canal, agenteId) === PESO_DO_CANAL.WHATSAPP_LIVRE
  );

// A caixa que já vem marcada para quem começa a atender sem canal nenhum, com a leitura das caixas pronta e completa
// (sem a L2, as ocupadas não aparecem e toda caixa parece livre):
// - #3211 (nota 5 do mockup): o agente contratado, com uma caixa livre só na conta, recebe essa;
// - #3785: qualquer agente, com um WhatsApp livre só na conta, recebe esse.
// Nos outros casos, a pessoa escolhe. O primeiro argumento são as props da gaveta de onde e quando.
export const unicaCaixaLivre = (
  { canais, atuais, agente, estadoCanais, semLeitura },
  { comecando = false } = {}
) => {
  if (!comecando || estadoCanais !== 'pronto' || semLeitura) return null;
  if ((atuais || []).length || agente?.channels_count) return null;
  if (ehContratado(agente)) {
    const livres = (canais || []).filter(canal => !canal.occupied_by);
    if (livres.length === 1) return livres[0].inbox_id;
  }
  const whats = whatsAppsLivres(canais, agente?.id);
  return whats.length === 1 ? whats[0].inbox_id : null;
};

// #1369 — o tipo de cada caixa na lista de onde atende ("HUBBER COMUNIDADE · WhatsApp"), pelo canal que a leitura das
// caixas diz (#3785: a Channel::Api da WAHA é WhatsApp) ou pelo `channel_type` da própria caixa
// (AGENTS.JORNADA.ONDE_QUANDO.TIPO.<chave>). Tipo sem nome claro para quem lê fica sem etiqueta: Twilio (SMS ou
// WhatsApp), X e a API pura ("API" não diz nada a quem atende).
const TIPO_DO_CANAL = {
  whatsapp: 'WHATSAPP',
  instagram: 'INSTAGRAM',
  facebook: 'FACEBOOK',
  site: 'SITE',
  email: 'EMAIL',
  telegram: 'TELEGRAM',
};
const TIPO_DA_CAIXA = {
  [INBOX_TYPES.WHATSAPP]: 'WHATSAPP',
  [INBOX_TYPES.INSTAGRAM]: 'INSTAGRAM',
  [INBOX_TYPES.WEB]: 'SITE',
  [INBOX_TYPES.EMAIL]: 'EMAIL',
  [INBOX_TYPES.FB]: 'FACEBOOK',
  [INBOX_TYPES.TELEGRAM]: 'TELEGRAM',
  [INBOX_TYPES.SMS]: 'SMS',
  [INBOX_TYPES.LINE]: 'LINE',
  [INBOX_TYPES.TIKTOK]: 'TIKTOK',
};

export const chaveDoTipoDaCaixa = canal =>
  TIPO_DO_CANAL[canal?.canal] || TIPO_DA_CAIXA[canal?.channel_type] || null;
