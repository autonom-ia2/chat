// Onde cada coisa que o Guia muda aparece no painel (#4084).
//
// `telas`: começo do endereço (depois de /accounts/:id/) das telas que mostram o
// recurso. `sempre`: listas que o painel inteiro usa (menu, filtros, escolhas),
// relidas em qualquer tela. `naTela`: lista da própria tela, relida no lugar
// quando a pessoa está no meio de algo e a tela não pode ser refeita.
import { isAConversationRoute } from 'dashboard/helper/routeHelpers';
import { recursoEhDe } from './contaMudou';

// Etiquetas, caixas, times e respostas prontas ficam guardadas no navegador. O
// desfazer não troca a chave do servidor, então a releitura leva uma chave nova.
const chaveNova = () => ({ newKey: `guia-${Date.now()}` });

const RECURSOS = {
  conta: {
    telas: ['settings/general', 'settings/conversation-workflow'],
    sempre: dispatch => dispatch('accounts/get', { silent: true }),
  },
  agents: {
    telas: [
      'settings/agents',
      'settings/teams',
      'settings/custom-roles',
      'settings/funcoes-da-equipe',
    ],
    sempre: dispatch => dispatch('agents/get'),
  },
  custom_roles: {
    telas: [
      'settings/custom-roles',
      'settings/funcoes-da-equipe',
      'settings/agents',
    ],
    naTela: dispatch => dispatch('customRole/getCustomRole'),
  },
  teams: {
    telas: ['settings/teams'],
    sempre: dispatch => dispatch('teams/revalidate', chaveNova()),
  },
  inboxes: {
    telas: ['settings/inboxes', 'settings/templates', 'crm/caixas'],
    sempre: dispatch => dispatch('inboxes/revalidate', chaveNova()),
  },
  inbox_members: { telas: ['settings/inboxes'] },
  assignment_policies: {
    telas: ['settings/assignment-policy', 'settings/inboxes'],
  },
  agent_capacity_policies: { telas: ['settings/assignment-policy'] },
  sla_policies: { telas: ['settings/sla'] },
  labels: {
    telas: ['settings/labels'],
    sempre: dispatch => dispatch('labels/revalidate', chaveNova()),
  },
  canned_responses: {
    telas: ['settings/canned-response'],
    sempre: dispatch => dispatch('revalidateCannedResponses', chaveNova()),
  },
  macros: {
    telas: ['settings/macros'],
    sempre: dispatch => dispatch('macros/get'),
  },
  custom_attribute_definitions: {
    telas: ['settings/custom-attributes'],
    sempre: dispatch => dispatch('attributes/get'),
  },
  custom_filters: {
    telas: [],
    sempre: dispatch =>
      Promise.all([
        dispatch('customViews/get', 'conversation'),
        dispatch('customViews/get', 'contact'),
      ]),
  },
  automation_rules: {
    telas: ['settings/automation', 'automacoes'],
    naTela: dispatch => dispatch('automations/get'),
  },
  webhooks: {
    telas: ['settings/integrations'],
    naTela: dispatch => dispatch('webhooks/get'),
  },
  dashboard_apps: {
    telas: ['settings/integrations'],
    naTela: dispatch => dispatch('dashboardApps/get'),
  },
  integrations: { telas: ['settings/integrations'] },
  agent_bots: {
    telas: ['settings/agent-bots', 'settings/inboxes'],
    naTela: dispatch => dispatch('agentBots/get'),
  },
  // Conversa e mensagem chegam sozinhas, pelo tempo real.
  conversations: { telas: [] },
  contacts: { telas: ['contacts', 'relacionamentos', 'companies'] },
  companies: { telas: ['companies', 'contacts', 'relacionamentos'] },
  relationships: { telas: ['relationships', 'relacionamentos', 'contacts'] },
  relacionamentos: { telas: ['relacionamentos', 'contacts'] },
  fidelidade: { telas: ['fidelidade'] },
  crm: {
    telas: ['crm', 'settings/assignment-policy/handoff', 'relacionamentos'],
  },
  'autonomia/agents': {
    telas: ['agents', 'autonomia', 'settings/inboxes'],
    // A lista traz menos campos que a ficha: na ficha, relê só o agente dela.
    naTela: (dispatch, { params, path }) => {
      if (params.agentId)
        return dispatch('autonomiaAgents/show', Number(params.agentId));
      return path.endsWith('/agents') && dispatch('autonomiaAgents/get');
    },
  },
  'autonomia/automacoes': { telas: ['automacoes'] },
  'autonomia/aprovacoes': { telas: ['automacoes'] },
  'autonomia/insurance': {
    telas: ['autonomia/insurance', 'agents', 'relacionamentos'],
  },
  'autonomia/prospecting': {
    telas: ['autonomia/prospecting', 'settings/prospecting'],
  },
  campaigns: { telas: ['campaigns'] },
  whatsapp_api_campaigns: { telas: ['campaigns'] },
  email_campaigns: { telas: ['campaigns'] },
  campaign_imports: { telas: ['campaigns', 'contacts'] },
  ctwa_tracked_links: { telas: ['campaigns'] },
  brand_kits: { telas: ['campaigns'] },
  ritmo_de_envio: { telas: ['campaigns'] },
  portals: { telas: ['portals'] },
};

// Mostram um pouco de tudo o que a conta já tem.
const TELAS_DE_TUDO = ['primeiros-passos', 'settings/inicio'];

const FAMILIAS = Object.keys(RECURSOS);

const cadastroDe = recurso =>
  RECURSOS[FAMILIAS.find(familia => recursoEhDe(recurso, familia))];

const enderecoNaConta = path => {
  const partes = path.split('/');
  return partes.slice(partes.indexOf('accounts') + 2).join('/');
};

export const telaMostra = (rota, recurso) => {
  const endereco = enderecoNaConta(rota.path);
  const comeca = tela => recursoEhDe(endereco, tela);
  if (TELAS_DE_TUDO.some(comeca)) return true;
  const cadastro = cadastroDe(recurso);
  // Recurso sem cadastro pode estar em qualquer tela, menos nas de conversa, que
  // já se atualizam pelo tempo real.
  if (!cadastro) return !isAConversationRoute(rota.name, true);
  return cadastro.telas.some(comeca);
};

const reler = (recursos, tipo, dispatch, rota) => {
  const leituras = new Set(
    recursos.map(recurso => cadastroDe(recurso)?.[tipo]).filter(Boolean)
  );
  return Promise.allSettled(
    [...leituras].map(leitura => leitura(dispatch, rota))
  );
};

export const relerListasDoPainel = (recursos, dispatch) =>
  reler(recursos, 'sempre', dispatch);

export const relerListasDaTela = (recursos, dispatch, rota) =>
  reler(
    recursos.filter(recurso => telaMostra(rota, recurso)),
    'naTela',
    dispatch,
    rota
  );
