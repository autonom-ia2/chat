import CrmKanbanAPI from 'dashboard/api/crmKanban';
import { crmSubjectsChange } from './useCrmConversationStages';

// #3401: a caixa de resposta, o aviso de repasse e o painel mostram os mesmos cards. Quem pede enquanto o pedido da mesma
// conversa está a caminho recebe a mesma resposta. Depois que os assuntos mudam, o pedido é outro: nunca a resposta de antes.
const aCaminho = new Map();

export function lerAssuntosDaConversa(conversationId) {
  const chave = `${CrmKanbanAPI.url}:${conversationId}:${crmSubjectsChange.value.version}`;
  if (!aCaminho.has(chave)) {
    aCaminho.set(
      chave,
      CrmKanbanAPI.getConversationSubjects(conversationId).finally(() =>
        aCaminho.delete(chave)
      )
    );
  }
  return aCaminho.get(chave);
}
