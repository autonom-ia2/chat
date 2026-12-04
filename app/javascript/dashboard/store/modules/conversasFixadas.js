// #3363 — os números das conversas que a pessoa fixou. Ficam fora do objeto da conversa: o aviso ao vivo, a busca e a
// releitura trocam a conversa inteira e apagariam o alfinete.
import ConversasFixadasAPI from '../../api/conversasFixadas';
import types from '../mutation-types';

// null = ainda não leu.
export const state = { ids: null };

export const getters = {
  getIds: $state => $state.ids,
};

let leituras = 0;
let escritas = 0;

export const actions = {
  // Lê tudo do servidor: ao abrir a lista, ao voltar a conexão e quando a pessoa fixa ou desafixa, aqui ou em outra tela.
  ler: async ({ commit, dispatch }) => {
    leituras += 1;
    const vez = leituras;
    const escritasAntes = escritas;
    try {
      const { data } = await ConversasFixadasAPI.get();
      if (vez !== leituras) return;
      // Fixou no meio da leitura: a resposta pode ser de antes disso.
      if (escritasAntes !== escritas) await dispatch('ler');
      else commit(types.SET_CONVERSAS_FIXADAS, data.payload);
    } catch {
      // Fica o que havia; o próximo aviso ou a volta da conexão lê de novo.
    }
  },

  fixar: async ({ commit, state: $state }, id) => {
    await ConversasFixadasAPI.fixar(id);
    escritas += 1;
    commit(types.SET_CONVERSAS_FIXADAS, [
      ...new Set([...($state.ids || []), id]),
    ]);
  },

  desafixar: async ({ commit, state: $state }, id) => {
    await ConversasFixadasAPI.desafixar(id);
    escritas += 1;
    commit(
      types.SET_CONVERSAS_FIXADAS,
      ($state.ids || []).filter(fixada => fixada !== id)
    );
  },
};

export const mutations = {
  [types.SET_CONVERSAS_FIXADAS]($state, ids) {
    $state.ids = ids;
  },
};

export default { namespaced: true, state, getters, actions, mutations };
