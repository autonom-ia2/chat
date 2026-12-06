// #3419 — dados inventados e respostas de mentira das histórias do número bloqueado pelo WhatsApp. Só a história usa.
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
const pessoa = papel => ({
  id: 1,
  name: 'Marina Alves',
  available_name: 'Marina',
  email: 'marina@exemplo.com.br',
  account_id: 1,
  type: 'user',
  role: papel,
  permissions: [papel],
  ui_settings: {},
  accounts: [
    {
      id: 1,
      name: 'Loja Exemplo',
      role: papel,
      permissions: [papel],
      status: 'active',
    },
  ],
});
const caixa = cena => ({
  id: 5,
  name: 'Vendas Centro',
  channel_type: 'Channel::Api',
  waha_provider: true,
  waha_phone_number: '+5511900000003',
  // Na cena que termina conectada, o servidor já tirou a caixa da lista das que caíram.
  waha_desconectada: !cena.voltaConectada,
  waha_desconectada_desde: Math.floor(Date.now() / 1000) - 2 * 60 * 60,
  waha_motivo: cena.motivo,
  additional_attributes: {},
  working_hours: [],
});

// O bloqueio acaba hoje, daqui a umas quatro horas, numa hora redonda.
const HORA = 60 * 60;
const fimDoBloqueio = () => {
  const daquiA4h = Math.floor(Date.now() / 1000) + 4 * HORA;
  return daquiA4h - (daquiA4h % (30 * 60));
};

const BASE = { phone: null, connected: false, inbox_phone: '5511900000003' };
const comPrazo = () => ({
  ...BASE,
  status: 'banned',
  banned_until: fimDoBloqueio(),
  ban_cause: 'blocked_by_users',
  can_change_number: true,
});
// O WhatsApp disse que acabava hoje, uma hora atrás, e ainda não liberou.
const prazoVencido = () => ({
  ...comPrazo(),
  banned_until: fimDoBloqueio() - 5 * HORA,
});
const SEM_PRAZO = {
  ...BASE,
  status: 'banned',
  banned_until: null,
  ban_cause: null,
  can_change_number: true,
};
const DO_MEMBRO = {
  ...SEM_PRAZO,
  can_change_number: false,
  ask_names: ['Carla'],
};
const NOSSO_LADO = { ...BASE, status: 'engine_issue' };
const LIGADA = {
  ...BASE,
  status: 'connected',
  connected: true,
  phone: '5511900000003',
};
const LIGADA_NO_OUTRO = {
  ...BASE,
  status: 'connected',
  connected: true,
  phone: '5511900000007',
  inbox_phone: '5511900000007',
};
const QR_DO_OUTRO = {
  ...BASE,
  status: 'awaiting_scan',
  qr: '2@historia-3419-outro-numero,exemplo,sem-valor',
};

const GESTORA = 'administrator';
const AGENTE = 'agent';
const CONEXAO = '/app/accounts/1/settings/inboxes/5/connection';
const DO_MEMBRO_URL = '/app/accounts/1/autonomia/invite-connection/5';
const LISTA = '/app/accounts/1/inbox/5';

// conexao: uma resposta por consulta; a última se repete. depoisDoToque: o que vem depois de pedir o QR Code. toques: o que vem
// depois de cada pedido, em ordem.
export const CENAS = {
  'faixa-bloqueada': {
    papel: GESTORA,
    caminho: LISTA,
    motivo: 'banned',
    conexao: () => [comPrazo()],
  },
  'com-prazo': {
    papel: GESTORA,
    motivo: 'banned',
    caminho: CONEXAO,
    conexao: () => [comPrazo()],
  },
  'confirmar-outro': {
    papel: GESTORA,
    motivo: 'banned',
    caminho: CONEXAO,
    conexao: () => [comPrazo()],
    clicar: ['Conectar outro número'],
  },
  'qr-outro': {
    papel: GESTORA,
    motivo: 'banned',
    caminho: CONEXAO,
    conexao: () => [comPrazo()],
    depoisDoToque: [QR_DO_OUTRO],
    clicar: ['Conectar outro número', 'Sim, mostrar o QR Code'],
  },
  'outro-conectou': {
    papel: GESTORA,
    motivo: 'banned',
    voltaConectada: true,
    caminho: CONEXAO,
    conexao: () => [comPrazo()],
    depoisDoToque: [QR_DO_OUTRO, QR_DO_OUTRO, LIGADA_NO_OUTRO],
    clicar: ['Conectar outro número', 'Sim, mostrar o QR Code'],
  },
  voltou: {
    papel: GESTORA,
    motivo: 'banned',
    voltaConectada: true,
    caminho: CONEXAO,
    conexao: () => [comPrazo(), LIGADA],
  },
  'sem-prazo': {
    papel: GESTORA,
    motivo: 'banned',
    caminho: CONEXAO,
    conexao: () => [SEM_PRAZO],
  },
  'prazo-vencido': {
    papel: GESTORA,
    motivo: 'banned',
    caminho: CONEXAO,
    conexao: () => [prazoVencido()],
  },
  membro: {
    papel: AGENTE,
    motivo: 'banned',
    caminho: DO_MEMBRO_URL,
    conexao: () => [DO_MEMBRO],
  },
  // Desistiu do outro número antes de ler: a explicação volta, com o botão de conectar o próprio número quando o bloqueio acabar.
  desistiu: {
    papel: GESTORA,
    motivo: 'banned',
    caminho: CONEXAO,
    conexao: () => [comPrazo()],
    toques: [[QR_DO_OUTRO], [{ ...comPrazo(), number_released: true }]],
    clicar: [
      'Conectar outro número',
      'Sim, mostrar o QR Code',
      'Desistir do outro número',
    ],
  },
  // O mesmo, sem prazo: aqui o botão de conectar o próprio número aparece (com prazo, a tela volta sozinha ao QR Code no fim dele).
  'desistiu-sem-prazo': {
    papel: GESTORA,
    motivo: 'banned',
    caminho: CONEXAO,
    conexao: () => [SEM_PRAZO],
    toques: [[QR_DO_OUTRO], [{ ...SEM_PRAZO, number_released: true }]],
    clicar: [
      'Conectar outro número',
      'Sim, mostrar o QR Code',
      'Desistir do outro número',
    ],
  },
  'faixa-nosso-lado': {
    papel: GESTORA,
    motivo: 'engine_issue',
    caminho: LISTA,
    conexao: () => [NOSSO_LADO],
  },
  'nosso-lado': {
    papel: GESTORA,
    motivo: 'engine_issue',
    caminho: CONEXAO,
    conexao: () => [NOSSO_LADO],
  },
};

const LISTAS = [
  '/agents',
  '/teams',
  '/custom_filters',
  '/dashboard_apps',
  '/custom_attribute_definitions',
];

const proxima = (lista, estado) => {
  const resposta = lista[Math.min(estado.vez, lista.length - 1)];
  estado.vez += 1;
  return resposta;
};

const responder = ({ url }, cena, estado) => {
  const caminho = url.split('?')[0];
  // O membro não é convidado desta caixa: o painel cai na API do membro.
  if (caminho.includes('/autonomia/invite_connection')) return [403, {}];
  if (caminho.endsWith('/reconnect')) {
    estado.toques = (estado.toques || 0) + 1;
    estado.lista =
      cena.toques?.[estado.toques - 1] || cena.depoisDoToque || estado.lista;
    estado.vez = 0;
    return [200, {}];
  }
  if (caminho.endsWith('/connection') || caminho.endsWith('/status'))
    return [200, proxima(estado.lista, estado)];
  if (caminho.includes('/trazida')) return [200, { disponivel: false }];
  if (caminho.includes('/profile')) return [200, pessoa(cena.papel)];
  if (caminho.endsWith('/notifications/unread_count')) return [200, 0];
  if (caminho.endsWith('/accounts/1')) return [200, CONTA];
  if (LISTAS.some(nome => caminho.endsWith(nome))) return [200, []];
  if (caminho.endsWith('/inboxes')) return [200, { payload: [caixa(cena)] }];
  return [200, { payload: [], data: { payload: [], meta: {} }, meta: {} }];
};

export const prepararLoja = (store, nome) => {
  const cena = CENAS[nome];
  const estado = { vez: 0, lista: cena.conexao() };
  window.globalConfig = { INSTALLATION_NAME: 'Chat2You' };
  window.chatwootConfig = { hostURL: '' };
  window.axios = axios.create({
    adapter: async config => {
      const [status, data] = responder(config, cena, estado);
      const resposta = {
        data: structuredClone(data),
        status,
        statusText: status === 200 ? 'OK' : 'Forbidden',
        headers: {},
        config,
      };
      if (status >= 400) {
        const erro = new Error('recusado');
        erro.response = resposta;
        throw erro;
      }
      return resposta;
    },
  });
  store.state.auth.currentUser = pessoa(cena.papel);
  store.state.route = { params: { accountId: 1 }, query: {} };
  store.commit('accounts/ADD_ACCOUNT', CONTA);
  store.commit('inboxes/SET_INBOXES', [caixa(cena)]);
  return cena;
};
