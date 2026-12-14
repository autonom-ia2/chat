import types from '../../../mutation-types';
import MessageApi from '../../../../api/inbox/message';
import { bordasDaLacuna } from '../mensagemAtualizada';
import { inicioDaConferencia, LIMITE_DO_INTERVALO } from '../janelaDeMensagens';

const MENSAGENS_POR_PAGINA = 20;

const acharConversa = (state, conversationId) =>
  state.allConversations.find(({ id }) => id === conversationId);

// O que a tela tinha quando a busca começou.
const retrato = chat => new Map(chat?.messages.map(item => [item.id, item]));

const buscar = async (conversationId, referencias) => {
  const { data } = await MessageApi.getPreviousMessages({
    conversationId,
    byDate: true,
    ...referencias,
  });
  return data;
};

const trocarPeloFim = (
  { commit, dispatch },
  conversationId,
  { meta, fim, data = fim, ...resto }
) => {
  commit(`conversationMetadata/${types.SET_CONVERSATION_METADATA}`, {
    id: conversationId,
    data: meta,
  });
  commit(types.SET_MESSAGE_WINDOW, {
    id: conversationId,
    data,
    todas: fim.length < MENSAGENS_POR_PAGINA,
    ...resto,
  });
  commit(types.SET_CHAT_DATA_FETCHED, conversationId);
  dispatch('autoTranslateMessages', conversationId);
};

export default {
  // #3326: as fechadas da caixa saem da memória, e abrir uma delas a busca de novo.
  esquecerFechadasDaCaixa: ({ commit, state }, inboxId) => {
    state.allConversations
      .filter(
        ({ id, inbox_id: caixa }) =>
          caixa === inboxId && id !== state.selectedChatId
      )
      .forEach(({ id }) => commit(types.DELETE_CONVERSATION, id));
  },

  // #3359: a conversa volta a ser as últimas mensagens, como ao abrir. O resto vem ao rolar, sem trecho faltando.
  relerDoFim: async (contexto, conversationId) => {
    const noPedido = retrato(acharConversa(contexto.state, conversationId));
    const { meta, payload: fim } = await buscar(conversationId);
    trocarPeloFim(contexto, conversationId, { meta, fim, noPedido });
  },

  // #3359: na volta da conexão, busca as últimas e tudo o que há entre a primeira da memória e elas. Não depende de saber
  // quando a conexão caiu, e quem lê o histórico continua onde estava. Devolve true quando não deu para completar (a
  // abertura tinha falhado, ou faltam mais de 1000): a conversa foi relida do fim.
  conferirNaVolta: async (contexto, conversationId) => {
    const { state } = contexto;
    const noPedido = retrato(acharConversa(state, conversationId));
    const { meta, payload: fim } = await buscar(conversationId);
    const chat = acharConversa(state, conversationId);
    if (!chat) return false;

    const inicio = chat.dataFetched ? inicioDaConferencia(chat) : undefined;
    const doFim = { meta, fim, noPedido };
    if (!inicio) {
      trocarPeloFim(contexto, conversationId, doFim);
      return true;
    }

    const alcanca = !fim.length || fim.some(({ id }) => id === inicio.id);
    let intervalo = [];
    if (!alcanca) {
      try {
        ({ payload: intervalo } = await buscar(conversationId, {
          after: inicio.id,
          before: fim[0].id,
        }));
      } catch (error) {
        // Sem o trecho do meio, valem as últimas, que já vieram: a resposta nova do cliente está nelas. Se nenhuma é nova, não
        // há o que mostrar, e quem lê o histórico continua onde estava.
        const naMemoria = new Set(chat.messages.map(({ id }) => id));
        if (fim.every(({ id }) => naMemoria.has(id))) return false;
      }
    }
    const completo =
      alcanca ||
      (intervalo[0]?.id === inicio.id &&
        intervalo.length < LIMITE_DO_INTERVALO);
    if (!completo) {
      trocarPeloFim(contexto, conversationId, doFim);
      return true;
    }

    // A conversa foi relida enquanto a API respondia: já está em dia.
    const atual = acharConversa(state, conversationId);
    if (!atual?.messages.some(({ id }) => id === inicio.id)) return false;

    trocarPeloFim(contexto, conversationId, {
      ...doFim,
      data: [...intervalo, ...fim],
      aPartirDe: inicio.id,
    });
    return false;
  },

  // #3359: o link da busca traz até 1000 mensagens a partir da procurada. As seguintes vêm quando a pessoa chega perto.
  carregarLacuna: async ({ commit, dispatch, state }, conversationId) => {
    const chat = acharConversa(state, conversationId);
    if (!chat?.lacunaApos) return;

    const { lacunaApos } = chat;
    const { payload } = await buscar(conversationId, {
      after: lacunaApos,
      before: bordasDaLacuna(chat).depois.id,
    });
    commit(types.FILL_MESSAGE_GAP, {
      id: conversationId,
      lacunaApos,
      data: payload,
    });
    dispatch('autoTranslateMessages', conversationId);
  },
};
