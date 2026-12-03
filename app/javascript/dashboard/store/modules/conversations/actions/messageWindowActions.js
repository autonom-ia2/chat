import types from '../../../mutation-types';
import MessageApi from '../../../../api/inbox/message';
import { bordasDaLacuna } from '../mensagemAtualizada';

const MENSAGENS_POR_PAGINA = 20;

export default {
  // #3359: a conversa volta a ser as últimas mensagens, como ao abrir. O resto vem ao rolar, sem trecho faltando.
  relerDoFim: async ({ commit, dispatch }, conversationId) => {
    const {
      data: { meta, payload },
    } = await MessageApi.getPreviousMessages({ conversationId, byDate: true });
    commit(`conversationMetadata/${types.SET_CONVERSATION_METADATA}`, {
      id: conversationId,
      data: meta,
    });
    commit(types.SET_MESSAGE_WINDOW, {
      id: conversationId,
      data: payload,
      todas: payload.length < MENSAGENS_POR_PAGINA,
    });
    commit(types.SET_CHAT_DATA_FETCHED, conversationId);
    dispatch('autoTranslateMessages', conversationId);
  },

  // #3359: o link da busca traz até 1000 mensagens a partir da procurada. As seguintes vêm quando a pessoa chega perto.
  carregarLacuna: async ({ commit, dispatch, state }, conversationId) => {
    const chat = state.allConversations.find(({ id }) => id === conversationId);
    if (!chat?.lacunaApos) return;

    const { lacunaApos } = chat;
    const {
      data: { payload },
    } = await MessageApi.getPreviousMessages({
      conversationId,
      after: lacunaApos,
      before: bordasDaLacuna(chat).depois.id,
      byDate: true,
    });
    commit(types.FILL_MESSAGE_GAP, {
      id: conversationId,
      lacunaApos,
      data: payload,
    });
    dispatch('autoTranslateMessages', conversationId);
  },
};
