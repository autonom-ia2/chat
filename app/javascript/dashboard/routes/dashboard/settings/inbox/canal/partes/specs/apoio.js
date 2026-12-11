// #3669 — o que os testes das partes do canal têm em comum: os textos de verdade (pt_BR), a loja e o link do roteador.
import { createStore } from 'vuex';
import canais from 'dashboard/i18n/locale/pt_BR/canaisDeAtendimento.json';
import agents from 'dashboard/i18n/locale/pt_BR/agents.json';
import inboxMgmt from 'dashboard/i18n/locale/pt_BR/inboxMgmt.json';

const textos = { ...canais, ...agents, ...inboxMgmt };

export const traduzir = (chave, valores = {}) => {
  const achado = chave.split('.').reduce((no, parte) => no?.[parte], textos);
  if (typeof achado !== 'string') return chave;
  return Object.entries(valores).reduce(
    (resultado, [nome, valor]) => resultado.split(`{${nome}}`).join(valor),
    achado
  );
};

export const RouterLink = {
  props: ['to'],
  template: '<a :data-to="JSON.stringify(to)"><slot /></a>',
};

export const CANAL = {
  id: 42,
  name: 'WhatsApp Loja Centro',
  enable_auto_assignment: true,
  auto_assignment_config: { max_assignment_limit: 8 },
};
export const EU = {
  id: 1,
  name: 'Ana Souza',
  role: 'administrator',
  availability_status: 'online',
};
export const BRUNO = {
  id: 2,
  name: 'Bruno Lima',
  role: 'administrator',
  availability_status: 'online',
};
export const CARLA = {
  id: 3,
  name: 'Carla Dias',
  role: 'agent',
  availability_status: 'offline',
};

// `estado` é lido a cada consulta: o teste muda flags e equipe sem montar outra loja.
export const criarLoja = (estado, acoes = {}) =>
  createStore({
    getters: {
      getCurrentAccountId: () => 7,
      getCurrentUser: () => EU,
      'accounts/isFeatureEnabledonAccount': () => (conta, nome) =>
        conta === 7 && (estado.flags || []).includes(nome),
      'accounts/getAccount': () => () => ({
        id: 7,
        autonomia_agente_ia_por_caixa: Boolean(estado.piloto),
        features: {},
      }),
      'agents/getAgents': () => estado.equipe || [EU, BRUNO, CARLA],
    },
    actions: {
      'agents/get': () => estado.equipeChega !== false,
      'inboxes/updateInbox': () => {},
      ...acoes,
    },
  });

export const global = (loja, stubs = {}) => ({
  plugins: [loja],
  mocks: { $t: traduzir },
  stubs: { RouterLink, Avatar: true, AvisoQuemVeNoCrm: true, ...stubs },
});
