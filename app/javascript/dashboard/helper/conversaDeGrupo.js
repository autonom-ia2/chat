// #3943 — a conversa é de grupo, lista de transmissão ou canal do WhatsApp? O mesmo critério do servidor
// (Crm::WhatsappGroupDetector): o fim do chat id, lido do contato (chat_id, jid) ou do vínculo com a caixa
// (source_id, que só vem pelo websocket), e só nos canais de WhatsApp.
import { INBOX_TYPES } from 'dashboard/helper/inbox';

const CANAIS = [INBOX_TYPES.WHATSAPP, INBOX_TYPES.API];
const FINS_DE_GRUPO = ['@g.us', '@broadcast', '@newsletter'];

export const conversaDeGrupo = conversa => {
  if (!CANAIS.includes(conversa?.meta?.channel || conversa?.channel)) {
    return false;
  }
  const atributos = conversa.meta?.sender?.custom_attributes || {};
  const chatId =
    [
      atributos.waha_whatsapp_chat_id,
      atributos.waha_whatsapp_jid,
      conversa.contact_inbox?.source_id,
    ]
      .map(valor => String(valor || '').trim())
      .find(Boolean) || '';
  return FINS_DE_GRUPO.some(fim => chatId.toLowerCase().endsWith(fim));
};
