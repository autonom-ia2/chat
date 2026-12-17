import { frontendURL } from 'dashboard/helper/URLHelper.js';
import {
  AUTONOMIA_PERMISSIONS,
  AUTONOMIA_TOOLS_MANAGE_PERMISSION,
  DESEMPENHO_VIEW_PERMISSION,
  PROSPECTING_PERMISSIONS,
  INSURANCE_PERMISSIONS,
} from 'dashboard/constants/permissions.js';
import store from 'dashboard/store';
import {
  contaDaRota,
  ensureOfertaDaProspeccao,
  ensureProspectingEnabled,
  papelNaConta,
} from './contaDaRota';
import { cotacaoAbre } from './insurance/cotacaoAbre';
import { painelDesempenhoLigado } from './agentes/composables/usePainelDesempenho';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import { comFlags } from 'dashboard/helper/comFlags';
// #2692 — Prospecção nova (protótipo), atrás da flag prospeccao_nova.
import { acharRoutes } from './prospecting/achar/acharRoutes';
import {
  ROTA_DA_OFERTA,
  inicioDaProspeccao,
} from './prospecting/prospeccaoAbre';

// Lazy-loaded pages (owned by HUB / CONSTRUTOR / PAINEL implementers).
// Dynamic imports keep this NAV module self-contained and code-split the
// Autonomia bundle out of the main dashboard chunk.
// #1181: a lista, a criação e a página do agente passam por seletores que escolhem a
// página antiga ou a nova pela flag autonomia_agents_journey (a antiga continua no mesmo pedaço).
const AgentesListaEntrada = () =>
  import('./agentes/entrada/AgentesListaEntrada.vue');
const AgentesCriarEntrada = () =>
  import('./agentes/entrada/AgentesCriarEntrada.vue');
const AgentePaginaEntrada = () =>
  import('./agentes/entrada/AgentePaginaEntrada.vue');
// #2226 — painel de desempenho do agente (PR 1: protótipo com dados inventados).
const DesempenhoPage = () => import('./agentes/pages/DesempenhoPage.vue');
// #2858 F2 — a vitrine de ferramentas prontas.
const VitrinePage = () => import('./agentes/vitrine/pages/VitrinePage.vue');
// #2469 (PR 3a do #2436) — a página do cartão de um post ou anúncio com o cuidado dos comentários.
const AgenteDoPostPage = () => import('./agentes/pages/AgenteDoPostPage.vue');
// #3211 — a página do agente pronto que a pessoa contrata (Seguro Viagem Universal).
const ContratadoModeloPage = () =>
  import('./agentes/pages/ContratadoModeloPage.vue');
const ProspectingSearchPage = () =>
  import('./prospecting/pages/ProspectingSearchPage.vue');
const ProspectingListsPage = () =>
  import('./prospecting/pages/ProspectingListsPage.vue');
// #3912 PR 2 — a oferta da Prospecção, para quem administra a conta sem ela.
const ProspeccaoOfertaPage = () =>
  import('./prospecting/pages/ProspeccaoOfertaPage.vue');
const InviteConnectionPage = () => import('./pages/InviteConnectionPage.vue');
const InsurancePage = () => import('./insurance/pages/InsurancePage.vue');

// Prospecção e Cotação (#452): Ver lê, Editar escreve; o backend aplica o mesmo corte.
const prospectingMeta = {
  permissions: ['administrator', ...PROSPECTING_PERMISSIONS],
};
const prospectingManageMeta = {
  permissions: ['administrator', 'prospecting_manage'],
};
const insuranceMeta = {
  permissions: ['administrator', ...INSURANCE_PERMISSIONS],
};

// Agentes Autonom.ia (#452): custom roles with autonomia_view see and test agents; creating
// one needs autonomia_manage. The backend enforces the same split.
const agentsMeta = {
  permissions: ['administrator', ...AUTONOMIA_PERMISSIONS],
};
const agentsManageMeta = {
  permissions: ['administrator', 'autonomia_manage'],
};
// #2251 — o painel de desempenho tem chave própria (só ver), independente de ver os agentes.
const desempenhoMeta = {
  permissions: ['administrator', DESEMPENHO_VIEW_PERMISSION],
};

// Gate POR CONTA (aditivo, ISOLADO): mantém o ENV master (kill-switch global,
// exposto como window.globalConfig.AUTONOMIA_AGENTS_ENABLED) como pré-condição E
// exige a conta marcada como habilitada pelo gate isolado, exposto no payload da
// conta via `autonomia_agents_enabled` (_account.json.jbuilder ->
// Autonomia::Agents::Config.enabled?). NÃO depende do sistema de features do
// Chatwoot. Com a conta OFF, a rota redireciona para 'home' (recurso invisível,
// igual ao 404 do backend). Sem regressão: ENV OFF segue bloqueando todas as contas.
const ensureAutonomiaEnabled = async (to, _from, next) => {
  const masterEnabled =
    window.globalConfig?.AUTONOMIA_AGENTS_ENABLED === 'true';
  const account = masterEnabled ? await contaDaRota(to) : null;
  const accountEnabled = account?.autonomia_agents_enabled === true;

  if (masterEnabled && accountEnabled) {
    next();
    return;
  }
  next({ name: 'home', params: to.params });
};

// #2226 — o painel de desempenho, além do ENV master, exige a nova jornada e a flag
// agentes_painel_desempenho na conta. Quem abre: administrador ou função com desempenho_view (#2251).
const ensureDesempenhoEnabled = async (to, _from, next) => {
  const masterEnabled =
    window.globalConfig?.AUTONOMIA_AGENTS_ENABLED === 'true';
  const account = masterEnabled ? await contaDaRota(to) : null;
  if (painelDesempenhoLigado(account)) {
    next();
    return;
  }
  next({ name: 'home', params: to.params });
};

// Módulo Cotação (Insurance): ENV master INSURANCE_QUOTING_ENABLED (kill-switch global,
// window.globalConfig) E a página abre na conta (#3719 PR 3c, decisão 15): a marca do super admin ou o plano, inclusive
// em pausa ou com a Cotação bloqueada (`autonomia_insurance_pagina`), ou a oferta para quem administra a conta
// (`autonomia_insurance_oferta`). Mesmo contrato do backend.
// Link direto / F5: espera a conta (contaDaRota), como os outros guardas. O papel vem da conta do endereço (`to`,
// `papelNaConta`).
const ensureInsuranceEnabled = async (to, _from, next) => {
  const masterEnabled =
    window.globalConfig?.INSURANCE_QUOTING_ENABLED === 'true';
  const account = masterEnabled ? await contaDaRota(to) : null;
  const accountEnabled = cotacaoAbre(
    account,
    papelNaConta(to) === 'administrator'
  );

  if (masterEnabled && accountEnabled) {
    next();
    return;
  }
  next({ name: 'home', params: to.params });
};

export const routes = [
  {
    // Sem caixa no endereço, a de quem recebeu convite. Com ela, também a do membro que reconecta (#3326).
    path: frontendURL(
      'accounts/:accountId/autonomia/invite-connection/:inboxId?'
    ),
    name: 'autonomia_invite_connection',
    meta: {
      permissions: ['administrator', 'agent', 'custom_role'],
    },
    component: InviteConnectionPage,
  },
  {
    path: frontendURL('accounts/:accountId/agents'),
    name: 'autonomia_agents_index',
    meta: agentsMeta,
    beforeEnter: ensureAutonomiaEnabled,
    component: AgentesListaEntrada,
  },
  {
    // #2858 F2 — atrás das flags agente_ferramentas_prontas e agente_ferramentas_prontas_vitrine; quem vê é quem cuida
    // das ferramentas (administrador ou a chave autonomia_tools_manage), a mesma regra do servidor.
    path: frontendURL('accounts/:accountId/agents/ferramentas-prontas'),
    name: 'autonomia_agents_vitrine',
    meta: {
      permissions: ['administrator', AUTONOMIA_TOOLS_MANAGE_PERMISSION],
      featureFlag: FEATURE_FLAGS.AGENTE_FERRAMENTAS_PRONTAS_VITRINE,
    },
    beforeEnter: [
      ensureAutonomiaEnabled,
      comFlags(
        FEATURE_FLAGS.AGENTE_FERRAMENTAS_PRONTAS,
        FEATURE_FLAGS.AGENTE_FERRAMENTAS_PRONTAS_VITRINE
      ),
    ],
    component: VitrinePage,
  },
  {
    path: frontendURL('accounts/:accountId/agents/new'),
    name: 'autonomia_agents_builder',
    meta: agentsManageMeta,
    beforeEnter: ensureAutonomiaEnabled,
    component: AgentesCriarEntrada,
  },
  {
    // #2469: atrás da flag do cuidado (meta_ads_comentarios_ia, "Sem chave nova"). Quem vê qual post ou anúncio, o
    // servidor decide (as guardas da tela do cuidado de cada um).
    path: frontendURL('accounts/:accountId/agents/posts/:careId'),
    name: 'autonomia_post_comments',
    meta: { ...agentsMeta, featureFlag: FEATURE_FLAGS.META_ADS_COMENTARIOS_IA },
    beforeEnter: [
      ensureAutonomiaEnabled,
      comFlags(FEATURE_FLAGS.META_ADS_COMENTARIOS_IA),
    ],
    component: AgenteDoPostPage,
    props: route => ({ careId: route.params.careId }),
  },
  {
    // #3273 — a página do Seguro Auto Justos: a mesma página do modelo, atrás da flag do Justos. Caminho fixo e ANTES de
    // `prontos/:modelo`, que só abre com a flag da Universal (R-P30, R-P31).
    path: frontendURL('accounts/:accountId/agents/prontos/seguro_auto_justos'),
    name: 'autonomia_contratado_justos',
    meta: {
      ...agentsManageMeta,
      featureFlag: FEATURE_FLAGS.AGENTE_SEGURO_AUTO_JUSTOS,
    },
    beforeEnter: [
      ensureAutonomiaEnabled,
      comFlags(FEATURE_FLAGS.AGENTE_SEGURO_AUTO_JUSTOS),
    ],
    component: ContratadoModeloPage,
    props: { modelo: 'seguro_auto_justos' },
  },
  {
    // #3967 — a página do Seguro Garantia Akad, atrás da flag dela e, como a do Justos, antes de `prontos/:modelo`.
    path: frontendURL(
      'accounts/:accountId/agents/prontos/seguro_garantia_akad'
    ),
    name: 'autonomia_contratado_garantia',
    meta: {
      ...agentsManageMeta,
      featureFlag: FEATURE_FLAGS.AGENTE_SEGURO_GARANTIA_AKAD,
    },
    beforeEnter: [
      ensureAutonomiaEnabled,
      comFlags(FEATURE_FLAGS.AGENTE_SEGURO_GARANTIA_AKAD),
    ],
    component: ContratadoModeloPage,
    props: { modelo: 'seguro_garantia_akad' },
  },
  {
    // #3211 — atrás da flag agente_seguro_viagem_universal. Vem ANTES da página do agente: `prontos` não pode casar
    // como `:agentId`. Contratar é escrever: quem pode é quem gerencia os agentes (o servidor confere de novo).
    path: frontendURL('accounts/:accountId/agents/prontos/:modelo'),
    name: 'autonomia_contratado_modelo',
    meta: {
      ...agentsManageMeta,
      featureFlag: FEATURE_FLAGS.AGENTE_SEGURO_VIAGEM_UNIVERSAL,
    },
    beforeEnter: [
      ensureAutonomiaEnabled,
      comFlags(FEATURE_FLAGS.AGENTE_SEGURO_VIAGEM_UNIVERSAL),
    ],
    component: ContratadoModeloPage,
    props: route => ({ modelo: route.params.modelo }),
  },
  {
    path: frontendURL(
      'accounts/:accountId/agents/:agentId/:tab(test|knowledge|channels|performance|tune|publish)?'
    ),
    name: 'autonomia_agent_panel',
    meta: agentsMeta,
    beforeEnter: ensureAutonomiaEnabled,
    component: AgentePaginaEntrada,
    props: route => ({
      agentId: route.params.agentId,
      tab: route.params.tab || 'test',
    }),
  },
  {
    // Agente nosso e de outro sistema (`?origem=webhook`), como a página do agente (#1648).
    path: frontendURL('accounts/:accountId/agents/:agentId/desempenho'),
    name: 'autonomia_agent_desempenho',
    meta: desempenhoMeta,
    beforeEnter: ensureDesempenhoEnabled,
    component: DesempenhoPage,
    props: route => ({ agentId: route.params.agentId }),
  },
  // #3912 PR 2 — a oferta: só o administrador (começar é plano com a Hub2You). Com a Prospecção já aberta, o guarda
  // segue para o começo dela; quem administra pode buscar.
  {
    path: frontendURL('accounts/:accountId/autonomia/prospecting/oferta'),
    name: ROTA_DA_OFERTA,
    meta: { permissions: ['administrator'] },
    beforeEnter: ensureOfertaDaProspeccao(to =>
      inicioDaProspeccao({
        novaOn: store.getters['accounts/isFeatureEnabledonAccount'](
          Number(to.params.accountId),
          FEATURE_FLAGS.PROSPECCAO_NOVA
        ),
        podeBuscar: true,
      })
    ),
    component: ProspeccaoOfertaPage,
  },
  {
    path: frontendURL('accounts/:accountId/autonomia/prospecting/search'),
    name: 'autonomia_prospecting_search',
    meta: prospectingMeta,
    beforeEnter: ensureProspectingEnabled,
    component: ProspectingSearchPage,
  },
  {
    path: frontendURL('accounts/:accountId/autonomia/prospecting/lists'),
    name: 'autonomia_prospecting_lists',
    meta: prospectingMeta,
    beforeEnter: ensureProspectingEnabled,
    component: ProspectingListsPage,
  },
  {
    path: frontendURL('accounts/:accountId/autonomia/prospecting/settings'),
    name: 'autonomia_prospecting_settings',
    meta: prospectingManageMeta,
    beforeEnter: ensureProspectingEnabled,
    redirect: to => ({
      name: 'settings_prospecting_index',
      params: to.params,
    }),
  },
  ...acharRoutes,
  {
    path: frontendURL('accounts/:accountId/autonomia/insurance'),
    name: 'autonomia_insurance',
    meta: insuranceMeta,
    beforeEnter: ensureInsuranceEnabled,
    redirect: to => ({
      name: 'autonomia_insurance_connections',
      params: to.params,
    }),
  },
  {
    path: frontendURL('accounts/:accountId/autonomia/insurance/connections'),
    name: 'autonomia_insurance_connections',
    meta: insuranceMeta,
    beforeEnter: ensureInsuranceEnabled,
    component: InsurancePage,
    props: { tab: 'connections' },
  },
  {
    path: frontendURL('accounts/:accountId/autonomia/insurance/agent'),
    name: 'autonomia_insurance_agent',
    meta: insuranceMeta,
    beforeEnter: ensureInsuranceEnabled,
    component: InsurancePage,
    props: { tab: 'agent' },
  },
];

export default { routes };
