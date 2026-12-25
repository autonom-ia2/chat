// Onde cada coisa que o Guia muda aparece no painel (#4084).
//
// `telas`: começo do endereço (depois de /accounts/:id/) das telas que mostram o
// recurso. `sempre`: listas que o painel inteiro usa (menu, filtros, escolhas),
// relidas em qualquer tela. `naTela`: lista da própria tela, relida no lugar
// quando a pessoa está no meio de algo e a tela não pode ser refeita. `menosEm`:
// tela que acompanha essa mudança sozinha e não pode ser refeita por ela.
import { isAConversationRoute } from 'dashboard/helper/routeHelpers';
import { relerNomesDasEtiquetas } from 'dashboard/composables/useNomeDaEtiqueta';
import { recursoEhDe } from './contaMudou';

// Etiquetas, caixas, times e respostas prontas ficam guardadas no navegador. O
// desfazer não troca a chave do servidor, então a releitura leva uma chave nova.
const chaveNova = () => ({ newKey: `guia-${Date.now()}` });

// Conectar, reconectar ou ajustar um canal: cada tipo tem o próprio caminho.
const CANAIS = {
  telas: ['settings/inboxes', 'settings/templates', 'crm/caixas'],
  sempre: dispatch => dispatch('inboxes/revalidate', chaveNova()),
};
const CONTATOS = { telas: ['contacts', 'relacionamentos', 'companies'] };
const IMPORTACOES = { telas: [...CONTATOS.telas, 'settings/data'] };
const AGENTES = { telas: ['agents', 'autonomia'] };
const POSTS = { telas: ['seus-posts', 'agents', 'campaigns'] };
const LIGACOES = { telas: ['calls'] };
const ETIQUETAS = {
  telas: ['settings/labels'],
  sempre: dispatch => dispatch('labels/revalidate', chaveNova()),
};
const CRM = {
  telas: ['crm', 'settings/assignment-policy/handoff', 'relacionamentos'],
};
const AGENTES_DE_IA = {
  telas: ['agents', 'autonomia', 'settings/inboxes'],
  // A lista traz menos campos que a ficha: na ficha, relê só o agente dela.
  naTela: (dispatch, { params, path }) => {
    if (params.agentId)
      return dispatch('autonomiaAgents/show', Number(params.agentId));
    return path.endsWith('/agents') && dispatch('autonomiaAgents/get');
  },
};
// Só aparece na conversa ou no próprio Guia, que já se atualizam, ou não muda
// nada que uma tela mostre.
const SEM_TELA = { telas: [] };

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
  inboxes: CANAIS,
  callbacks: CANAIS,
  channels: CANAIS,
  email_oauth_apps: CANAIS,
  google: CANAIS,
  instagram: CANAIS,
  microsoft: CANAIS,
  tiktok: CANAIS,
  twitter: CANAIS,
  waha_inboxes: CANAIS,
  waha_member_connections: CANAIS,
  whatsapp: CANAIS,
  whatsapp_hybrid_connections: CANAIS,
  'autonomia/inboxes': { telas: ['settings/inboxes', 'crm/caixas', 'agents'] },
  inbox_members: { telas: ['settings/inboxes'] },
  assignment_policies: {
    telas: ['settings/assignment-policy', 'settings/inboxes'],
  },
  agent_capacity_policies: { telas: ['settings/assignment-policy'] },
  sla_policies: { telas: ['settings/sla'] },
  labels: ETIQUETAS,
  // Quem mostra o nome troca na hora: nenhuma tela é refeita, e a busca fica.
  nomes_de_etiquetas: { telas: [], sempre: relerNomesDasEtiquetas },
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
  notion: { telas: ['settings/integrations'] },
  saml_settings: { telas: ['settings/security'] },
  notification_settings: {
    telas: ['profile'],
    naTela: dispatch => dispatch('userNotificationSettings/get'),
  },
  agent_bots: {
    telas: ['settings/agent-bots', 'settings/inboxes'],
    naTela: dispatch => dispatch('agentBots/get'),
  },
  // Conversa e mensagem chegam sozinhas, pelo tempo real.
  conversations: SEM_TELA,
  conversa_canal: SEM_TELA,
  // Marcar tudo como lido não vem pelo tempo real: o número do sino é relido.
  notifications: {
    telas: ['inbox-view'],
    sempre: dispatch => dispatch('notifications/unReadCount'),
  },
  waha_calls: LIGACOES,
  whatsapp_calls: LIGACOES,
  upload: SEM_TELA,
  branded_email_layout: SEM_TELA,
  csat_survey_responses: { telas: ['reports/csat'] },
  contacts: CONTATOS,
  contact_inboxes: CONTATOS,
  'actions/contact_merge': CONTATOS,
  bulk_actions: CONTATOS,
  contact_imports: IMPORTACOES,
  data_imports: IMPORTACOES,
  companies: { telas: ['companies', 'contacts', 'relacionamentos'] },
  relationships: { telas: ['relationships', 'relacionamentos', 'contacts'] },
  relacionamentos: { telas: ['relacionamentos', 'contacts'] },
  fidelidade: { telas: ['fidelidade'] },
  crm: CRM,
  'autonomia/agents': AGENTES_DE_IA,
  'autonomia/build_threads': AGENTES,
  'autonomia/contratados': AGENTES,
  'autonomia/ferramentas_prontas': AGENTES,
  captain: { telas: ['captain', ...AGENTES.telas] },
  agentes_do_post: POSTS,
  seus_posts: POSTS,
  avisos_da_venda: POSTS,
  vendas_no_direct: POSTS,
  'autonomia/automacoes': { telas: ['automacoes'] },
  'autonomia/aprovacoes': { telas: ['automacoes'] },
  'autonomia/decisores': { telas: ['automacoes'] },
  'autonomia/decisoes': { telas: ['automacoes'] },
  'autonomia/invite_connection': {
    telas: ['autonomia/invite-connection', 'crm'],
  },
  'autonomia/avisos': SEM_TELA,
  'autonomia/builder_images': SEM_TELA,
  'autonomia/conversations': SEM_TELA,
  'autonomia/copilot': SEM_TELA,
  'autonomia/tarefas': SEM_TELA,
  'autonomia/vigias': SEM_TELA,
  'autonomia/insurance': {
    telas: ['autonomia/insurance', 'agents', 'relacionamentos'],
  },
  'autonomia/prospecting': {
    telas: ['autonomia/prospecting', 'settings/prospecting'],
  },
  campaigns: { telas: ['campaigns'] },
  campaign_journey: { telas: ['campaigns'] },
  whatsapp_api_campaigns: { telas: ['campaigns'] },
  email_campaigns: { telas: ['campaigns'] },
  campaign_imports: { telas: ['campaigns', 'contacts'] },
  ctwa_tracked_links: { telas: ['campaigns'] },
  brand_kits: { telas: ['campaigns'] },
  brand_kit_imports: { telas: ['campaigns'] },
  whatsapp_template_consent: { telas: ['campaigns', 'settings/templates'] },
  whatsapp_template_suggestions: { telas: ['campaigns', 'settings/templates'] },
  ritmo_de_envio: { telas: ['campaigns'] },
  portals: { telas: ['portals'] },
  onboarding: { telas: ['onboarding', 'settings/general'] },
  // #4087 — monta o funil, as etiquetas e o agente de IA da conta. Refeita no
  // meio da montagem, a tela dela tiraria a pessoa de onde está.
  primeiros_passos: {
    telas: [...ETIQUETAS.telas, ...CRM.telas, ...AGENTES_DE_IA.telas],
    menosEm: ['primeiros-passos'],
    sempre: ETIQUETAS.sempre,
    naTela: AGENTES_DE_IA.naTela,
  },
};

// Mostram um pouco de tudo o que a conta já tem.
const TELAS_DE_TUDO = ['primeiros-passos', 'settings/inicio'];

const FAMILIAS = Object.keys(RECURSOS);

export const cadastroDe = recurso =>
  RECURSOS[FAMILIAS.find(familia => recursoEhDe(recurso, familia))];

const enderecoNaConta = path => {
  const partes = path.split('/');
  return partes.slice(partes.indexOf('accounts') + 2).join('/');
};

export const telaMostra = (rota, recurso) => {
  const endereco = enderecoNaConta(rota.path);
  const comeca = tela => recursoEhDe(endereco, tela);
  const cadastro = cadastroDe(recurso);
  if (cadastro?.menosEm?.some(comeca)) return false;
  if (TELAS_DE_TUDO.some(comeca)) return true;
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
