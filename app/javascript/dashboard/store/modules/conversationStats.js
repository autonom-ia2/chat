import types from '../mutation-types';
import ConversationApi from '../../api/inbox/conversation';
import { debounce } from '@chatwoot/utils';

const state = {
  mineCount: 0,
  unAssignedCount: 0,
  allCount: 0,
  // #3901: as contagens são da visão (status, período…) que está na tela. Troca de visão ou contagem que falhou
  // desliga até a próxima resposta, e a aba nova mostra "—" (a lista antiga continua com o último número).
  atual: false,
  // #3901: a última página da lista falhou (não só a contagem): a tela diz "A lista não carregou".
  listaFalhou: false,
  // #3943: quantos grupos há em cada aba ({ me, unassigned, all }), na última resposta de "Quem espera".
  grupos: null,
};
const CONTAGEM_DESATUALIZADA = 'CONTAGEM_DESATUALIZADA';
const CONTAGEM_FALHOU = 'CONTAGEM_FALHOU';
const LISTA_PEDIDA = 'LISTA_PEDIDA';
const LISTA_FALHOU = 'LISTA_FALHOU';

export const getters = {
  getStats: $state => $state,
};

// Counts are shared across assignee tabs, pages, and sort orders.
const getViewKey = ({
  inboxId,
  status,
  labels,
  teamId,
  conversationType,
  queryData,
  daIa,
  esperandoMin,
  noFunil,
  desdeDias,
  quisComprar,
  ultimaMensagemDe,
  ultimaMensagemAte,
  fuso,
  semGrupos,
}) =>
  JSON.stringify([
    ConversationApi.url,
    queryData || {
      inboxId,
      status,
      labels,
      teamId,
      conversationType,
      // #1883: com o filtro do link, a contagem das abas é outra.
      daIa,
      esperandoMin,
      noFunil,
      desdeDias,
      quisComprar,
      // #3901: o período da última mensagem (e o fuso dos dias) também muda as contagens.
      ultimaMensagemDe,
      ultimaMensagemAte,
      fuso,
      // #3943: sem os grupos, as contagens são outras.
      semGrupos,
    },
  ]);

let activeView = { key: null, params: {}, committedRequestId: 0 };
let requestId = 0;
// #3901: a última leitura da lista. Uma contagem que chega antes não apaga a falha dela.
let pedidoDaLista = null;

const isCurrentRequest = request =>
  request.view === activeView && request.id >= activeView.committedRequestId;

const commitCounts = (commit, meta, request) => {
  if (!isCurrentRequest(request)) return;

  activeView.committedRequestId = request.id;
  commit(types.SET_CONV_TAB_META, meta);
};

const fetchMetaData = async (commit, params, request) => {
  if (!isCurrentRequest(request)) return;

  try {
    const response = params.queryData
      ? await ConversationApi.filter({ queryData: params.queryData, page: 1 })
      : await ConversationApi.meta(params);
    const {
      data: { meta },
    } = response;
    commitCounts(commit, meta, request);
  } catch (error) {
    if (isCurrentRequest(request)) commit(CONTAGEM_FALHOU);
  }
};

const debouncedFetchMetaData = debounce(fetchMetaData, 1000, false, 5000);
const longDebouncedFetchMetaData = debounce(fetchMetaData, 7500, false, 20000);
const superLongDebouncedFetchMetaData = debounce(
  fetchMetaData,
  15000,
  false,
  30000
);

const metaDebouncers = {
  default: debouncedFetchMetaData,
  long: longDebouncedFetchMetaData,
  superLong: superLongDebouncedFetchMetaData,
};

// allCount is 0 until a meta request succeeds; under load it stays 0, so treat
// the unknown case as a large account and poll slowest instead of fastest.
export const getMetaDebounceKey = allCount => {
  if (!allCount || allCount > 2000) return 'superLong';
  if (allCount > 100) return 'long';
  return 'default';
};

export const actions = {
  get: ({ commit, state: $state }, params = activeView.params) => {
    if (getViewKey(params) !== activeView.key) return;

    requestId += 1;
    metaDebouncers[getMetaDebounceKey($state.allCount)](commit, params, {
      view: activeView,
      id: requestId,
    });
  },
  onListRequestStarted({ commit }, params) {
    const key = getViewKey(params);
    if (key !== activeView.key) {
      activeView = { key, params, committedRequestId: 0 };
      commit(CONTAGEM_DESATUALIZADA);
    }
    commit(LISTA_PEDIDA);
    requestId += 1;
    pedidoDaLista = { view: activeView, id: requestId };
    return pedidoDaLista;
  },
  set({ commit }, { meta, request }) {
    commitCounts(commit, meta, request);
  },
  // #3901: a lista (que traz as contagens junto) falhou.
  falhou({ commit }, request) {
    if (request && request === pedidoDaLista) commit(LISTA_FALHOU);
  },
};

export const mutations = {
  [types.SET_CONV_TAB_META](
    $state,
    {
      mine_count: mineCount,
      unassigned_count: unAssignedCount,
      all_count: allCount,
      grupos,
    } = {}
  ) {
    $state.mineCount = mineCount;
    $state.allCount = allCount;
    $state.unAssignedCount = unAssignedCount;
    if (grupos) $state.grupos = grupos;
    $state.atual = true;
    $state.updatedOn = new Date();
  },
  [CONTAGEM_DESATUALIZADA]($state) {
    $state.atual = false;
  },
  [CONTAGEM_FALHOU]($state) {
    $state.atual = false;
  },
  [LISTA_PEDIDA]($state) {
    $state.listaFalhou = false;
  },
  [LISTA_FALHOU]($state) {
    $state.listaFalhou = true;
  },
};

export default {
  namespaced: true,
  state,
  getters,
  actions,
  mutations,
};
