import { MESSAGE_TYPE } from 'shared/constants/messages';

// #3360: reação, edição, desfecho de ligação e voto retirado também chegam como um aviso que a conversa não mostra. É a
// mesma regra do servidor (Waha::RichNative::HiddenActivity), que não deixa esse registro mexer na última atividade.
// O voto na enquete é escondido, mas é mensagem recebida: sobe a conversa no servidor e aqui.
export const ehRegistroEscondido = message =>
  message.message_type === MESSAGE_TYPE.ACTIVITY &&
  message.content_attributes?.c2y_hidden === true;
