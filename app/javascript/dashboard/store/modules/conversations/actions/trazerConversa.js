// Conversa que recebeu mensagem e não está no trecho carregado da lista: a mensagem não tem onde entrar. O servidor só
// manda a conversa junto quando algum campo dela muda (`conversation.updated`), e o cliente que já esperava resposta e
// escreve de novo não muda nenhum (#4258). Aqui o painel busca a conversa que falta, uma leitura por conversa, e a lista
// decide se ela aparece (status, aba, etiqueta, função da pessoa). Quem não pode ver a conversa recebe a recusa do
// servidor.
import types from '../../../mutation-types';
import ConversationApi from '../../../../api/inbox/conversation';
import wootConstants from 'dashboard/constants/globals';
import { MESSAGE_TYPE } from 'shared/constants/messages';
import { naCaixa } from 'dashboard/composables/chatlist/useFiltrosDoLinkNaCaixa';
import {
  contaComoMensagem,
  noIntervalo,
} from 'dashboard/helper/periodoDaUltimaMensagem';
import {
  isOnFoldersView,
  isOnMentionsView,
  isOnParticipatingView,
} from '../helpers/actionHelpers';

const { ME, UNASSIGNED, ALL } = wootConstants.ASSIGNEE_TYPE;

// Quem não pode ver a conversa não pede de novo a cada mensagem dela.
export const ESPERA_DEPOIS_DA_RECUSA_MS = 60000;

// Conversa sendo lida → mensagens dela que chegaram até a resposta.
const emLeitura = new Map();
// Conversa recusada → quando pode ser pedida de novo.
const recusadas = new Map();

const comPeriodo = ({ ultimaMensagemDe, ultimaMensagemAte }) =>
  Boolean(ultimaMensagemDe && ultimaMensagemAte);

// A conversa cabe em alguma aba já carregada? A que ainda não abriu lê a lista do servidor ao abrir.
const cabeNumaAbaCarregada = ({ state, rootGetters }, message) => {
  const aberta = state.conversationFilters.assigneeType;
  const responsavel = message.conversation?.assignee_id;
  const cabe = {
    [ME]: responsavel === rootGetters.getCurrentUserID,
    [UNASSIGNED]: !responsavel,
    [ALL]: true,
  };
  return [ME, UNASSIGNED, ALL].some(
    aba =>
      cabe[aba] &&
      (aba === aberta ||
        rootGetters['conversationPage/getCurrentPageFilter'](aba) > 0)
  );
};

// O que dá para saber só pela mensagem, sem ler a conversa.
const podeEntrarNaLista = (contexto, message) => {
  const { state, rootState } = contexto;
  // Só o servidor sabe quem foi mencionado e quem participa.
  if (isOnMentionsView(rootState) || isOnParticipatingView(rootState)) {
    return false;
  }
  // Pasta salva e filtro avançado: a lista confere os filtros deles.
  if (isOnFoldersView(rootState)) return true;
  // Fora da caixa não há lista na tela, e ela é lida de novo na volta.
  if (!naCaixa(rootState.route)) return false;
  if (state.appliedFilters.length) return true;

  const filtros = state.conversationFilters;
  // Spam e Lixeira: só o servidor sabe o que está em cada uma.
  if (filtros.pasta) return false;
  if (filtros.inboxId && Number(filtros.inboxId) !== message.inbox_id) {
    return false;
  }
  if (comPeriodo(filtros)) {
    // A contagem de todas as abas muda com a mensagem no período, mesmo a de uma aba que ainda não abriu.
    const { ultimaMensagemDe: de, ultimaMensagemAte: ate, fuso } = filtros;
    return noIntervalo(message.created_at, { de, ate }, fuso);
  }
  return cabeNumaAbaCarregada(contexto, message);
};

// Com o filtro "Última mensagem" (#3901), a resposta do atendente também põe a conversa no período.
const mensagemQueTraz = ({ state }, message) =>
  contaComoMensagem(message) &&
  (message.message_type === MESSAGE_TYPE.INCOMING ||
    comPeriodo(state.conversationFilters));

const acharConversa = (state, id) =>
  state.allConversations.find(conversa => conversa.id === id);

// As mensagens que chegaram enquanto o servidor respondia, depois da última que veio na conversa.
const juntarAsDaEspera = ({ commit, state }, id, mensagens) => {
  const ultima = Math.max(
    0,
    // A provisória (envio ainda sem resposta) tem uuid no lugar do id.
    ...acharConversa(state, id)
      .messages.map(item => item.id)
      .filter(Number.isInteger)
  );
  mensagens
    .filter(message => message.id > ultima)
    .forEach(message => {
      commit(types.ADD_MESSAGE, message);
      commit(types.UPDATE_CONVERSATION_LAST_ACTIVITY, {
        conversationId: id,
        lastActivityAt: message.conversation?.last_activity_at,
      });
    });
};

// A conversa saiu da lista (perdeu o acesso, foi apagada): a resposta que ainda vem não a devolve.
export const cancelarLeitura = id => emLeitura.delete(id);

// Com a leitura em andamento, toda mensagem da conversa espera por ela: a resposta de um colega também conta.
export const esperarLeitura = message => {
  const mensagens = emLeitura.get(message.conversation_id);
  mensagens?.push(message);
  return Boolean(mensagens);
};

export const faltaNaLista = (contexto, message) =>
  mensagemQueTraz(contexto, message) &&
  !acharConversa(contexto.state, message.conversation_id) &&
  podeEntrarNaLista(contexto, message);

export const trazerConversa = async (contexto, message) => {
  const { commit, dispatch, state } = contexto;
  const id = message.conversation_id;
  if (recusadas.get(id) > Date.now()) return;

  const mensagens = [message];
  emLeitura.set(id, mensagens);
  try {
    const { data } = await ConversationApi.show(id);
    recusadas.delete(id);
    if (emLeitura.get(id) !== mensagens) return;
    // A pessoa trocou de lista enquanto o servidor respondia.
    if (!podeEntrarNaLista(contexto, message)) return;
    // Se um evento já trouxe a conversa, ficam os dados do evento, que são mais novos.
    if (!acharConversa(state, id)) {
      commit(types.ADD_CONVERSATION, data);
      commit(`contacts/${types.SET_CONTACT_ITEM}`, data.meta.sender);
      dispatch('conversationLabels/setConversationLabel', {
        id,
        data: data.labels,
      });
    }
    juntarAsDaEspera(contexto, id, mensagens);
    if (comPeriodo(state.conversationFilters)) {
      dispatch('conversationStats/get');
    }
  } catch (error) {
    // Sem acesso: espera para pedir de novo. Falha de rede: a próxima mensagem, ou a volta da conexão, tenta outra vez.
    const { status } = error.response || {};
    if (status >= 400 && status < 500) {
      recusadas.set(id, Date.now() + ESPERA_DEPOIS_DA_RECUSA_MS);
    }
  } finally {
    if (emLeitura.get(id) === mensagens) emLeitura.delete(id);
  }
};
