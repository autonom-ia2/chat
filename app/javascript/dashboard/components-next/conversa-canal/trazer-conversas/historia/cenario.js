// #3326 — dados inventados e respostas de mentira das histórias de "Trazer conversas". Só a história usa.
import axios from 'axios';

const CONTA = {
  id: 1,
  name: 'Loja Exemplo',
  locale: 'pt_BR',
  features: {
    inbox_management: true,
    lista_quem_espera: true,
    conversa_cara_do_canal: true,
    menu_lateral_novo: true,
    crm_kanban: true,
    campaigns: true,
    autonomia_agents_journey: true,
    reports: true,
  },
  custom_attributes: { timezone: 'America/Sao_Paulo' },
  settings: { reporting_timezone: 'America/Sao_Paulo' },
  timezone: 'America/Sao_Paulo',
};
const EU = {
  id: 1,
  name: 'Marina Alves',
  available_name: 'Marina',
  email: 'marina@exemplo.com.br',
  account_id: 1,
  type: 'user',
  role: 'administrator',
  permissions: ['administrator'],
  ui_settings: {},
  accounts: [
    {
      id: 1,
      name: 'Loja Exemplo',
      role: 'administrator',
      permissions: ['administrator'],
      status: 'active',
    },
  ],
};
const CAIXA = {
  id: 5,
  name: 'Vendas Centro',
  channel_type: 'Channel::Api',
  waha_provider: true,
  waha_phone_number: '+5511900000003',
  additional_attributes: {},
  working_hours: [],
};

const epoch = texto => Math.floor(Date.parse(texto) / 1000);
const QUEDA = {
  de: epoch('2026-11-17T14:05:00-03:00'),
  ate: epoch('2026-12-03T14:18:00-03:00'),
};
const TRAZENDO = {
  ...QUEDA,
  situacao: 'trazendo',
  recente: true,
  chegou_em: epoch('2026-11-26T18:00:00-03:00'),
  trazidas: 2418,
  ja_existiam: 0,
  falharam: 0,
  sem_resposta: 0,
  sem_arquivo: 0,
};
const funcao = extras => ({
  disponivel: true,
  queda: QUEDA,
  recebe_grupos: true,
  trazida: null,
  ...extras,
});
const comTrazida = extras =>
  funcao({ trazida: { ...TRAZENDO, ...extras }, queda: null });

const LIGADA = { status: 'connected', connected: true, phone: '5511900000003' };
const CAIU = { status: 'disconnected', connected: false, phone: null };
const ESPERANDO = { status: 'awaiting_scan', connected: false, phone: null };

// conexao: uma resposta por consulta; a última se repete.
export const CENAS = {
  convite: { conexao: [ESPERANDO, LIGADA], funcao: funcao() },
  depois: { conexao: [LIGADA], funcao: funcao() },
  'sem-queda': { conexao: [LIGADA], funcao: funcao({ queda: null }) },
  'sem-grupos': {
    conexao: [LIGADA],
    funcao: funcao({ recebe_grupos: false }),
  },
  fila: {
    conexao: [LIGADA],
    funcao: comTrazida({ situacao: 'fila', chegou_em: null, trazidas: 0 }),
  },
  trazendo: { conexao: [LIGADA], funcao: comTrazida() },
  pronta: {
    conexao: [LIGADA],
    funcao: comTrazida({
      situacao: 'pronta',
      trazidas: 4863,
      ja_existiam: 112,
      falharam: 3,
      sem_resposta: 9,
      sem_arquivo: 27,
    }),
  },
  nada: {
    conexao: [LIGADA],
    funcao: comTrazida({ situacao: 'pronta', trazidas: 0, ja_existiam: 4975 }),
  },
  'caiu-de-novo': {
    conexao: [ESPERANDO, LIGADA],
    funcao: {
      ...comTrazida({ situacao: 'pronta', trazidas: 4863, recente: false }),
      queda: QUEDA,
    },
  },
  'so-falhas': {
    conexao: [LIGADA],
    funcao: comTrazida({ situacao: 'pronta', trazidas: 0, falharam: 214 }),
  },
  falhou: {
    conexao: [LIGADA],
    funcao: comTrazida({ situacao: 'falhou', trazidas: 0, chegou_em: null }),
  },
  parou: { conexao: [LIGADA], funcao: comTrazida({ situacao: 'parou' }) },
  'nao-continuou': {
    conexao: [LIGADA],
    funcao: comTrazida({ situacao: 'parou' }),
    recusa: true,
  },
  'nao-aceitou': { conexao: [LIGADA], funcao: funcao(), recusa: true },
  desconectada: { conexao: [CAIU], funcao: funcao() },
  'sem-funcao': { conexao: [LIGADA], funcao: { disponivel: false } },
};

const LISTAS = [
  '/agents',
  '/teams',
  '/custom_filters',
  '/dashboard_apps',
  '/custom_attribute_definitions',
];

const responder = ({ url, method }, cena, estado) => {
  if (url.endsWith('/connection')) {
    const resposta =
      cena.conexao[Math.min(estado.vez, cena.conexao.length - 1)];
    estado.vez += 1;
    return {
      inbox_phone: '5511900000003',
      wrong_phone: false,
      qr: null,
      ...resposta,
    };
  }
  if (url.includes('/trazida')) {
    if (method === 'post') {
      if (cena.recusa) throw new Error('recusado');
      estado.funcao = CENAS.fila.funcao;
    }
    return estado.funcao;
  }
  if (url.includes('/profile')) return EU;
  if (url.endsWith('/notifications/unread_count')) return 2;
  if (url.endsWith('/accounts/1')) return CONTA;
  // Estes recursos respondem com a lista direto.
  if (LISTAS.some(nome => url.split('?')[0].endsWith(nome))) return [];
  if (url.endsWith('/inboxes')) return { payload: [CAIXA] };
  return { payload: [], data: { payload: [], meta: {} }, meta: {} };
};

export const prepararLoja = (store, nome) => {
  const cena = CENAS[nome];
  const estado = { vez: 0, funcao: cena.funcao };
  window.globalConfig = { INSTALLATION_NAME: 'Chat2You' };
  window.chatwootConfig = { hostURL: '' };
  window.axios = axios.create({
    adapter: async config => ({
      data: structuredClone(responder(config, cena, estado)),
      status: 200,
      statusText: 'OK',
      headers: {},
      config,
    }),
  });
  store.state.auth.currentUser = EU;
  store.state.route = { params: { accountId: 1 }, query: {} };
  store.commit('accounts/ADD_ACCOUNT', CONTA);
  store.commit('inboxes/SET_INBOXES', [CAIXA]);
};
