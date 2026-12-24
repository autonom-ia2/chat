<script setup>
import { useRelationships } from 'dashboard/composables/useRelationships';
import { h, ref, computed, onMounted, watch } from 'vue';
import { useRoute } from 'vue-router';
import { provideSidebarContext, useSidebarResize } from './provider';
import { useMenuRecolheComOGuia } from './menuEGuia';
import { useAccount } from 'dashboard/composables/useAccount';
import { useConfig } from 'dashboard/composables/useConfig';
import { useKbd } from 'dashboard/composables/utils/useKbd';
import { useCommandBar } from '@chatwoot/jumpbar';
import { useMapGetter } from 'dashboard/composables/store';
import { useNomeDaEtiqueta } from 'dashboard/composables/useNomeDaEtiqueta';
import { useBrandedSidebar } from 'dashboard/composables/useBrandedSidebar';
import { useStore } from 'vuex';
import { useI18n } from 'vue-i18n';
import { useSidebarKeyboardShortcuts } from './useSidebarKeyboardShortcuts';
import { useScrollActiveItemIntoView } from 'dashboard/composables/useScrollActiveItemIntoView';
import { vOnClickOutside } from '@vueuse/components';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import { ROTAS_DA_JORNADA as MODELOS_WHATSAPP_ROTAS } from 'dashboard/routes/dashboard/campaigns/modelos/constants';
import { useWindowSize, useEventListener } from '@vueuse/core';
import { getUserPermissions } from 'dashboard/helper/permissionsHelper.js';
import { readsOnlyConversations } from 'dashboard/store/modules/conversations/helpers';
import {
  CRM_VIEW_PERMISSION,
  CRM_ADMIN_PERMISSION,
  CRM_MANAGE_AI_PERMISSION,
  AUTONOMIA_PERMISSIONS,
  AUTONOMIA_TOOLS_MANAGE_PERMISSION,
  CAMPAIGN_PERMISSIONS,
  PROSPECTING_PERMISSIONS,
  INSURANCE_PERMISSIONS,
  SLA_MANAGE_PERMISSION,
  META_ADS_VIEW_PERMISSION,
  META_ADS_MANAGE_PERMISSION,
  POSTS_PERMISSIONS,
  FIDELIDADE_PERMISSIONS,
} from 'dashboard/constants/permissions.js';
import { canViewRelationshipRecordsFrom } from 'dashboard/composables/useRelationshipPermissions';

import Button from 'dashboard/components-next/button/Button.vue';
import SidebarGroup from './SidebarGroup.vue';
import SidebarProfileMenu from './SidebarProfileMenu.vue';
import SidebarChangelogCard from './SidebarChangelogCard.vue';
import SidebarChangelogButton from './SidebarChangelogButton.vue';
import GuideSidebarEntry from 'dashboard/components/autonomia/guide/GuideSidebarEntry.vue';
import { prospectingSidebarItems } from 'dashboard/routes/dashboard/autonomia/prospecting/utils/prospectingSidebar';
import { soAOfertaDaProspeccao } from 'dashboard/routes/dashboard/autonomia/prospecting/prospeccaoAbre';
import {
  bookingSidebarGroup,
  crmCalendarSidebarItem,
} from 'dashboard/routes/dashboard/settings/booking/bookingAccess';
import { agentsSidebarItems } from 'dashboard/routes/dashboard/autonomia/agentes/utils/agentsSidebar';
import { withCampaignJourney } from 'dashboard/components-next/CampaignJourney/journeySidebar';
import ChannelLeaf from './ChannelLeaf.vue';
import ChannelIcon from 'next/icon/ChannelIcon.vue';
import EmojiIcon from 'next/emoji-icon-picker/EmojiIcon.vue';
import SidebarAccountSwitcher from './SidebarAccountSwitcher.vue';
import ForkSidebarNav from './fork/ForkSidebarNav.vue';
import { useFundoInerte } from './useFundoInerte';
import ComposeConversation from 'dashboard/components-next/NovaConversa/NovaConversaEntrada.vue';
import { useListaNova } from 'dashboard/components-next/Conversation/ListaDeConversas/useListaNova';
import { useAtalhoDaBusca } from 'dashboard/components-next/Conversation/ListaDeConversas/busca/atalhoDaBusca';
import { useQuemVeNumeros } from 'dashboard/routes/dashboard/crm/components/numeros/useQuemVeNumeros';
import { cotacaoAbre } from 'dashboard/routes/dashboard/autonomia/insurance/cotacaoAbre';
import {
  SIDEBAR_SORT_SECTIONS,
  getSidebarSortOptions,
  resolveSidebarSort,
  sortSidebarItems,
} from 'dashboard/helper/sidebarSort';

const props = defineProps({
  isMobileSidebarOpen: {
    type: Boolean,
    default: false,
  },
});

const emit = defineEmits([
  'closeKeyShortcutModal',
  'openKeyShortcutModal',
  'showCreateAccountModal',
  'closeMobileSidebar',
]);

const { accountScopedRoute, isOnChatwootCloud } = useAccount();
const { isEnterprise } = useConfig();
const store = useStore();

// Calls run on the enterprise-only API (cloud runs enterprise); hide the entry
// on community so it doesn't lead to a dashboard/CTA the backend can't serve.
const isCallsAvailable = computed(
  () => isOnChatwootCloud.value || isEnterprise
);
const searchShortcut = useKbd([`$mod`, 'k']);
// #2211: com a lista nova, a busca mora no topo da lista de conversas e ⌘/Ctrl+K foca o campo dela.
// A página /search continua existindo (link antigo, Guia 08.12), só sem entrada aqui.
const listaNova = useListaNova();
useAtalhoDaBusca();
const commandBar = useCommandBar();
const { t } = useI18n();

const isACustomBrandedInstance = useMapGetter(
  'globalConfig/isACustomBrandedInstance'
);
const globalConfig = useMapGetter('globalConfig/get');
const isRTL = useMapGetter('accounts/isRTL');

const { width: windowWidth } = useWindowSize();
const isMobile = computed(() => windowWidth.value < 768);

const accountId = useMapGetter('getCurrentAccountId');
const currentUserId = useMapGetter('getCurrentUserID');
const isFeatureEnabledonAccount = useMapGetter(
  'accounts/isFeatureEnabledonAccount'
);

// Fork (upgrade 4.20.1, #3120): the new command bar (jumpbar, #16503) stays off, so its search
// button never shows; ⌘K focuses the conversation list search (#2211).
const hasCommandBarV2 = computed(() => false);

const hasAdvancedAssignment = computed(() => {
  return isFeatureEnabledonAccount.value(
    accountId.value,
    FEATURE_FLAGS.ADVANCED_ASSIGNMENT
  );
});

// Captain (native) sidebar group is gated by the captain_integration feature flag,
// so disabling the feature per-account removes the "Capitão" menu item too.
const captainEnabled = computed(() => {
  return isFeatureEnabledonAccount.value(
    accountId.value,
    FEATURE_FLAGS.CAPTAIN
  );
});

// #3614: com a lista nova, o item do menu diz "Canais de atendimento", o mesmo nome da tela.
const canaisDeAtendimento = computed(() =>
  isFeatureEnabledonAccount.value(
    accountId.value,
    FEATURE_FLAGS.CANAIS_DE_ATENDIMENTO
  )
);

const hasConversationUnreadCounts = computed(() => {
  return isFeatureEnabledonAccount.value(
    accountId.value,
    FEATURE_FLAGS.CONVERSATION_UNREAD_COUNTS
  );
});

// SLA (CRM SLA management + SLA reports) is gated by the enterprise `sla` feature,
// mirroring the backend gate — the menu entries 404 without it, so hide them.
const slaFeatureEnabled = computed(() =>
  isFeatureEnabledonAccount.value(accountId.value, FEATURE_FLAGS.SLA)
);

const whatsappApiCampaignsEnabled = computed(
  () => globalConfig.value?.whatsappApiCampaignsEnabled === true
);
// Anúncios da Meta (#1047): por conta. Vê o item o administrador ou quem tem meta_ads_view (#1794) ou meta_ads_manage
// (#2070; a função guarda só a chave mais alta).
const metaAdsHubEnabled = computed(() =>
  isFeatureEnabledonAccount.value(accountId.value, FEATURE_FLAGS.META_ADS_HUB)
);
// Seus posts (#2302): por conta, flag seus_posts. Vê o item o administrador ou quem tem posts_view/posts_manage.
const seusPostsEnabled = computed(() =>
  isFeatureEnabledonAccount.value(accountId.value, FEATURE_FLAGS.SEUS_POSTS)
);

const crmKanbanEnabled = computed(
  () => globalConfig.value?.crmKanbanEnabled === true
);
const crmAiEnabled = computed(() => globalConfig.value?.crmAiEnabled === true);
// ENV master (kill-switch global) exposto ao FE via globalConfig.
const autonomiaAgentsMasterFlag = computed(
  () => globalConfig.value?.autonomiaAgentsEnabled === true
);
// Gate POR CONTA (ISOLADO): conta marcada como habilitada, exposta no payload da
// conta via `autonomia_agents_enabled` (_account.json.jbuilder ->
// Autonomia::Agents::Config.enabled?). NÃO depende do sistema de features do
// Chatwoot. O recurso só aparece quando a ENV master está ligada E a conta está
// marcada como habilitada.
const currentAccount = useMapGetter('accounts/getAccount');
const hasAutonomiaAgentsFeature = computed(
  () => currentAccount.value(accountId.value)?.autonomia_agents_enabled === true
);
const autonomiaAgentsFlag = computed(
  () => autonomiaAgentsMasterFlag.value && hasAutonomiaAgentsFeature.value
);
// Nova jornada de Agentes (#1181): o menu vira um item só, "Agentes".
const agentsJourneyOn = computed(() =>
  isFeatureEnabledonAccount.value(
    accountId.value,
    FEATURE_FLAGS.AUTONOMIA_AGENTS_JOURNEY
  )
);
// Modelos WhatsApp, nova jornada: o mesmo item do menu abre a tela nova.
const whatsappTemplatesJourneyOn = computed(() =>
  isFeatureEnabledonAccount.value(
    accountId.value,
    FEATURE_FLAGS.WHATSAPP_TEMPLATES_JOURNEY
  )
);
const emailCampaignEnabled = computed(
  () =>
    globalConfig.value?.emailCampaignEnabled === true && crmKanbanEnabled.value
);
// New campaign journey (#993): CAMPAIGN_JOURNEY_ENABLED swaps the Campanhas entries.
const campaignJourneyMenu = computed(() => ({
  enabled: globalConfig.value?.campaignJourneyEnabled === true,
  audiencesEnabled: globalConfig.value?.campaignImportEnabled === true,
  t,
  accountScopedRoute,
}));

const currentUser = useMapGetter('getCurrentUser');
const currentRole = useMapGetter('getCurrentRole');
const currentCustomRoleId = useMapGetter('getCurrentCustomRoleId');

const isAdministrator = computed(() => currentRole.value === 'administrator');
// Quem só lê conversas (#1800) não começa conversa nova.
// Nova conversa busca o contato na base: pede ver contatos (#1849). Sem isso, a pessoa começa pelo painel do contato.
const canStartConversation = computed(
  () =>
    !readsOnlyConversations(
      getUserPermissions(currentUser.value, accountId.value)
    ) &&
    canViewRelationshipRecordsFrom({
      getCurrentRole: currentRole.value,
      getCurrentCustomRoleId: currentCustomRoleId.value,
      getCurrentUser: currentUser.value,
      getCurrentAccountId: accountId.value,
    })
);
const hasAnyPermission = keys => {
  const permissions = getUserPermissions(currentUser.value, accountId.value);
  return keys.some(key => permissions.includes(key));
};

// Admins, or custom roles with autonomia_view/autonomia_manage (#452) — same gate as the backend.
const autonomiaAgentsEnabled = computed(
  () =>
    autonomiaAgentsFlag.value &&
    (isAdministrator.value || hasAnyPermission(AUTONOMIA_PERMISSIONS))
);
// #2858 F2 — vitrine de ferramentas prontas: com as duas flags na conta (as prontas e a vitrine), para quem cuida das
// ferramentas dos agentes (administrador ou a chave autonomia_tools_manage), a mesma regra do servidor.
const vitrineOn = computed(
  () =>
    autonomiaAgentsFlag.value &&
    isFeatureEnabledonAccount.value(
      accountId.value,
      FEATURE_FLAGS.AGENTE_FERRAMENTAS_PRONTAS
    ) &&
    isFeatureEnabledonAccount.value(
      accountId.value,
      FEATURE_FLAGS.AGENTE_FERRAMENTAS_PRONTAS_VITRINE
    ) &&
    (isAdministrator.value ||
      hasAnyPermission([AUTONOMIA_TOOLS_MANAGE_PERMISSION]))
);
// Campaign Management (in the Campaigns group since #725) reads campaign reports and CTWA links,
// gated by campaign_view (#452).
const canViewCampaigns = computed(
  () => isAdministrator.value || hasAnyPermission(CAMPAIGN_PERMISSIONS)
);
// crm_manage_ai seats reach the CRM handoff page without the admin-only assignment hub.
const showCrmHandoffEntry = computed(
  () =>
    !isAdministrator.value &&
    crmAiEnabled.value &&
    hasAnyPermission([CRM_MANAGE_AI_PERMISSION, CRM_ADMIN_PERMISSION])
);
// #2692 — Prospecção nova (protótipo): o menu abre as telas novas com a flag.
const prospeccaoNovaOn = computed(() =>
  isFeatureEnabledonAccount.value(
    accountId.value,
    FEATURE_FLAGS.PROSPECCAO_NOVA
  )
);
const autonomiaProspectingEnabled = computed(
  () =>
    (isAdministrator.value || hasAnyPermission(PROSPECTING_PERMISSIONS)) &&
    currentAccount.value(accountId.value)?.autonomia_prospecting_enabled ===
      true
);
// Módulo Cotação (Insurance): ENV master (kill-switch global, via globalConfig) E a página abre na conta, ou a oferta
// para quem administra (#3719 PR 3c, `cotacaoAbre`). Admin ou função com insurance_view/insurance_manage (#452), como
// no backend.
const autonomiaInsuranceEnabled = computed(
  () =>
    globalConfig.value?.insuranceQuotingEnabled === true &&
    (isAdministrator.value || hasAnyPermission(INSURANCE_PERMISSIONS)) &&
    cotacaoAbre(currentAccount.value(accountId.value), isAdministrator.value)
);

// LOCKED DECISION: administrators and plain (non-custom-role) agents keep full
// CRM access; custom-role seats need crm_view (crm_admin implies it).
const canViewCrm = computed(() => {
  if (currentRole.value === 'administrator' || !currentCustomRoleId.value) {
    return true;
  }
  const permissions = getUserPermissions(currentUser.value, accountId.value);
  return (
    permissions.includes(CRM_ADMIN_PERMISSION) ||
    permissions.includes(CRM_VIEW_PERMISSION)
  );
});

// CRM reports (Dashboard): admin/plain agent = full access, crm_view_reports for custom-role seats. With
// `crm_numeros_lentes` (#1897) Números also opens "Só eu" (plain agent, crm_view) and only who sees the team keeps
// the AI usage page.
const { abreNumeros: canViewCrmReports, veEquipe: canViewCrmTeamReports } =
  useQuemVeNumeros();

// CRM SLA management is admin-grade (administrators, crm_admin or sla_manage seats, #1618)
// AND requires the enterprise `sla` feature (the backend gate 404s without it).
const canManageCrmSla = computed(() => {
  if (!slaFeatureEnabled.value) return false;
  if (currentRole.value === 'administrator') return true;
  const permissions = getUserPermissions(currentUser.value, accountId.value);
  return (
    permissions.includes(CRM_ADMIN_PERMISSION) ||
    permissions.includes(SLA_MANAGE_PERMISSION)
  );
});

// Agendamento mora no CRM (#1212) como subgrupo (#1264): função só com
// Agendamento vê o grupo CRM só com ele, e dentro só Páginas e links; Kanban,
// Calendário, Meus horários e Meus números só aparecem para quem vê o CRM.
// Com o subgrupo, o Calendário é o primeiro filho dele (#1288); sem a flag do
// agendamento novo não há subgrupo e o Calendário segue solto no CRM.
const crmBookingGroup = computed(() =>
  bookingSidebarGroup({
    account: currentAccount.value(accountId.value),
    isAdministrator: isAdministrator.value,
    permissions: getUserPermissions(currentUser.value, accountId.value),
    canViewCrm: canViewCrm.value,
    t,
    accountScopedRoute,
  })
);

const showCrmSidebarEntry = computed(
  () =>
    crmKanbanEnabled.value &&
    (canViewCrm.value || crmBookingGroup.value.length > 0)
);

const hasFilteredUnreadCounts = computed(() => {
  return (
    hasConversationUnreadCounts.value &&
    isFeatureEnabledonAccount.value(
      accountId.value,
      FEATURE_FLAGS.UNREAD_COUNT_FOR_FILTERS
    )
  );
});

// Menu lateral novo do fork (#1617): reorganiza esta mesma lista; desligada, o menu de sempre.
const forkMenuOn = computed(() =>
  isFeatureEnabledonAccount.value(
    accountId.value,
    FEATURE_FLAGS.MENU_LATERAL_NOVO
  )
);

// Fork (upgrade 4.20.1, #3120): Data stays behind the data_import flag; upstream (#16181) shows it to
// every account, and its migration that turns the flag on everywhere is a no-op here.
const hasDataImport = computed(() => {
  return isFeatureEnabledonAccount.value(
    accountId.value,
    FEATURE_FLAGS.DATA_IMPORT
  );
});

const hasCaptainMcpServers = computed(() => {
  return isFeatureEnabledonAccount.value(
    accountId.value,
    FEATURE_FLAGS.CAPTAIN_MCP_SERVERS
  );
});

const fetchConversationUnreadCounts = ([currentAccountId, isEnabled]) => {
  if (!currentAccountId) return;

  if (!isEnabled) {
    store.dispatch('conversationUnreadCounts/clear');
    return;
  }

  store.dispatch('conversationUnreadCounts/get');
};

const fetchSidebarSortPreferences = ([currentAccountId, userId]) => {
  if (!currentAccountId || !userId) return;
  store.dispatch('sidebarSortPreferences/initialize');
};

// #3856: no celular, a gaveta aberta do menu novo é uma janela para o leitor de tela: papel de diálogo, nome e o
// fundo `inert` (useFundoInerte.js). Só no menu novo, que tem Fechar e Esc; o antigo não tem por onde sair. Fechada,
// fora da tela, a gaveta é que fica `inert` (no template): o leitor de tela e o Tab não passam pelo menu escondido.
const gavetaRef = ref(null);
// #4067: onde o ForkSidebarNav põe o botão Recolher.
const topoDoMenu = ref(null);
const gavetaModal = computed(
  () => forkMenuOn.value && isMobile.value && props.isMobileSidebarOpen
);
useFundoInerte(gavetaRef, gavetaModal);

const closeMobileSidebar = () => {
  if (!props.isMobileSidebarOpen) return;
  emit('closeMobileSidebar');
};

// #3856: o que a gaveta abre fora dela (criar conta, atalhos, aparência, suporte) fecha a gaveta antes. Aberta, o
// aria-modal dela esconderia a janela nova do leitor de tela.
const abrirCriarConta = () => {
  closeMobileSidebar();
  emit('showCreateAccountModal');
};
const abrirAtalhos = () => {
  closeMobileSidebar();
  emit('openKeyShortcutModal');
};

const toggleShortcutModalFn = show => {
  if (show) {
    abrirAtalhos();
  } else {
    emit('closeKeyShortcutModal');
  }
};

useSidebarKeyboardShortcuts(toggleShortcutModalFn);

const expandedItem = ref(null);

const setExpandedItem = name => {
  expandedItem.value = expandedItem.value === name ? null : name;
};

const {
  sidebarWidth,
  isCollapsed,
  setSidebarWidth,
  saveWidth,
  snapToCollapsed,
  snapToExpanded,
  COLLAPSED_THRESHOLD,
} = useSidebarResize();

// Cor de marca efetiva: só no tema claro (ver useBrandedSidebar). No escuro volta vazia, então
// todo o branding (bg da sidebar, var CSS, classe .sidebar-branded) se desliga automaticamente.
const { brandedColor: sidebarBackgroundColor } = useBrandedSidebar();
const hasBrandedSidebar = computed(() => Boolean(sidebarBackgroundColor.value));
const route = useRoute();
const navRef = ref(null);
// Grupo grande aberto (Configuracoes tem 17 itens) deixa o item ativo fora da
// area visivel; sem isso o menu parece travado.
useScrollActiveItemIntoView(navRef, () => route.fullPath);

const sidebarStyle = computed(() => ({
  ...(isMobile.value ? {} : { width: `${sidebarWidth.value}px` }),
  ...(hasBrandedSidebar.value
    ? {
        backgroundColor: sidebarBackgroundColor.value,
        '--sidebar-background-color': sidebarBackgroundColor.value,
      }
    : {}),
}));

// #3184 — o menu publica a largura para o Guia, e recolhe (sem gravar) quando o
// Guia abre. Ver menuEGuia.js.
useMenuRecolheComOGuia({ sidebarWidth, isCollapsed, celular: isMobile });

// On mobile, sidebar is always expanded (flyout mode)
const isEffectivelyCollapsed = computed(
  () => !isMobile.value && isCollapsed.value
);

// Resize handle logic
const isResizing = ref(false);
const startX = ref(0);
const startWidth = ref(0);

provideSidebarContext({
  expandedItem,
  setExpandedItem,
  isCollapsed: isEffectivelyCollapsed,
  sidebarWidth,
  isResizing,
});

// Get clientX from mouse or touch event
const getClientX = event =>
  event.touches ? event.touches[0].clientX : event.clientX;

const onResizeStart = event => {
  isResizing.value = true;
  startX.value = getClientX(event);
  startWidth.value = sidebarWidth.value;
  Object.assign(document.body.style, {
    cursor: 'col-resize',
    userSelect: 'none',
  });
  // Prevent default to avoid scrolling on touch
  event.preventDefault();
};

const onResizeMove = event => {
  if (!isResizing.value) return;

  const delta = isRTL.value
    ? startX.value - getClientX(event)
    : getClientX(event) - startX.value;
  setSidebarWidth(startWidth.value + delta);
};

const onResizeEnd = () => {
  if (!isResizing.value) return;

  isResizing.value = false;
  Object.assign(document.body.style, { cursor: '', userSelect: '' });

  // Snap to collapsed state if below threshold
  if (sidebarWidth.value < COLLAPSED_THRESHOLD) {
    snapToCollapsed();
  } else {
    saveWidth();
  }
};

const onResizeHandleDoubleClick = () => {
  if (isCollapsed.value) snapToExpanded();
  else snapToCollapsed();
};

// Support both mouse and touch events
useEventListener(document, 'mousemove', onResizeMove);
useEventListener(document, 'mouseup', onResizeEnd);
useEventListener(document, 'touchmove', onResizeMove, { passive: false });
useEventListener(document, 'touchend', onResizeEnd);

const inboxes = useMapGetter('inboxes/getInboxes');
const labels = useMapGetter('labels/getLabelsOnSidebar');
const { nomeDe: nomeDaEtiqueta } = useNomeDaEtiqueta();
const allUnreadCount = useMapGetter(
  'conversationUnreadCounts/getAllUnreadCount'
);
const getInboxUnreadCount = useMapGetter(
  'conversationUnreadCounts/getInboxUnreadCount'
);
const getLabelUnreadCount = useMapGetter(
  'conversationUnreadCounts/getLabelUnreadCount'
);
const getTeamUnreadCount = useMapGetter(
  'conversationUnreadCounts/getTeamUnreadCount'
);
const mentionsUnreadCount = useMapGetter(
  'conversationUnreadCounts/getMentionsUnreadCount'
);
const participatingUnreadCount = useMapGetter(
  'conversationUnreadCounts/getParticipatingUnreadCount'
);
const unattendedUnreadCount = useMapGetter(
  'conversationUnreadCounts/getUnattendedUnreadCount'
);
const getFolderUnreadCount = useMapGetter(
  'conversationUnreadCounts/getFolderUnreadCount'
);
const teams = useMapGetter('teams/getMyTeams');
const contactCustomViews = useMapGetter('customViews/getContactCustomViews');
const conversationCustomViews = useMapGetter(
  'customViews/getConversationCustomViews'
);
const getSidebarSectionSort = useMapGetter(
  'sidebarSortPreferences/getSectionSort'
);

onMounted(() => {
  store.dispatch('labels/get');
  store.dispatch('inboxes/get');
  store.dispatch('notifications/unReadCount');
  store.dispatch('teams/get');
  store.dispatch('attributes/get');
  store.dispatch('customViews/get', 'conversation');
  store.dispatch('customViews/get', 'contact');
});

watch([accountId, hasConversationUnreadCounts], fetchConversationUnreadCounts, {
  immediate: true,
});

watch([accountId, currentUserId], fetchSidebarSortPreferences, {
  immediate: true,
});

const hasUnreadCountsForSection = section => {
  if (section === SIDEBAR_SORT_SECTIONS.FOLDERS) {
    return hasFilteredUnreadCounts.value;
  }

  return hasConversationUnreadCounts.value;
};

const getSortOptionsForSection = section =>
  getSidebarSortOptions(section, {
    hasUnreadCounts: hasUnreadCountsForSection(section),
  });

const getSortForSection = section =>
  resolveSidebarSort(section, getSidebarSectionSort.value(section), {
    hasUnreadCounts: hasUnreadCountsForSection(section),
  });

const updateSortPreference = (section, sortBy) => {
  store.dispatch('sidebarSortPreferences/setSectionSort', {
    section,
    sortBy,
  });
};

const buildSortConfig = section => ({
  sortOptions: getSortOptionsForSection(section),
  activeSort: getSortForSection(section),
  onSortChange: sortBy => updateSortPreference(section, sortBy),
});

const sortedFolders = computed(() =>
  sortSidebarItems(conversationCustomViews.value, {
    sortBy: getSortForSection(SIDEBAR_SORT_SECTIONS.FOLDERS),
    labelKey: view => view.name,
    unreadCountKey: view => getFolderUnreadCount.value(view.id),
  })
);

const sortedTeams = computed(() =>
  sortSidebarItems(teams.value, {
    sortBy: getSortForSection(SIDEBAR_SORT_SECTIONS.TEAMS),
    labelKey: team => team.name,
    unreadCountKey: team => getTeamUnreadCount.value(team.id),
  })
);

const sortedInboxes = computed(() =>
  sortSidebarItems(inboxes.value, {
    sortBy: getSortForSection(SIDEBAR_SORT_SECTIONS.CHANNELS),
    labelKey: inbox => inbox.name,
    unreadCountKey: inbox => getInboxUnreadCount.value(inbox.id),
  })
);

const sortedLabels = computed(() =>
  sortSidebarItems(labels.value, {
    sortBy: getSortForSection(SIDEBAR_SORT_SECTIONS.LABELS),
    labelKey: label => label.title,
    unreadCountKey: label => getLabelUnreadCount.value(label.id),
  })
);

const newReportRoutes = () => [
  {
    name: 'Reports Agent',
    label: t('SIDEBAR.REPORTS_AGENT'),
    to: accountScopedRoute('agent_reports_index'),
    activeOn: ['agent_reports_show'],
  },
  {
    name: 'Reports Label',
    label: t('SIDEBAR.REPORTS_LABEL'),
    to: accountScopedRoute('label_reports_index'),
  },
  {
    name: 'Reports Inbox',
    label: t('SIDEBAR.REPORTS_INBOX'),
    to: accountScopedRoute('inbox_reports_index'),
    activeOn: ['inbox_reports_show'],
  },
  {
    name: 'Reports Team',
    label: t('SIDEBAR.REPORTS_TEAM'),
    to: accountScopedRoute('team_reports_index'),
    activeOn: ['team_reports_show'],
  },
];

const reportRoutes = computed(() => newReportRoutes());

const { navigationEnabled } = useRelationships();
const menuItems = computed(() => {
  const items = [
    // Trilha de onboarding: fica no topo para quem administra, e continua
    // acessível depois que a conta já está de pé.
    ...(isAdministrator.value
      ? [
          {
            name: 'FirstSteps',
            label: t('SIDEBAR.FIRST_STEPS'),
            icon: 'i-lucide-list-checks',
            to: accountScopedRoute('first_steps'),
            activeOn: ['first_steps'],
          },
        ]
      : []),
    {
      name: 'Inbox',
      label: t('SIDEBAR.INBOX'),
      icon: 'i-lucide-inbox',
      to: accountScopedRoute('inbox_view'),
      activeOn: ['inbox_view', 'inbox_view_conversation'],
      getterKeys: {
        count: 'notifications/getUnreadCount',
      },
    },
    {
      name: 'Conversation',
      label: t('SIDEBAR.CONVERSATIONS'),
      icon: 'i-lucide-message-circle',
      children: [
        {
          name: 'All',
          label: t('SIDEBAR.ALL_CONVERSATIONS'),
          icon: 'i-lucide-inbox',
          badgeCount: allUnreadCount.value,
          activeOn: ['inbox_conversation'],
          to: accountScopedRoute('home'),
        },
        {
          name: 'Mentions',
          label: t('SIDEBAR.MENTIONED_CONVERSATIONS'),
          icon: 'i-lucide-at-sign',
          badgeCount: hasFilteredUnreadCounts.value
            ? mentionsUnreadCount.value
            : 0,
          activeOn: ['conversation_through_mentions'],
          to: accountScopedRoute('conversation_mentions'),
        },
        {
          name: 'Participating',
          label: t('FORK_CONVERSATION_LIST.PARTICIPATING'),
          icon: 'i-lucide-user-round-check',
          badgeCount: hasFilteredUnreadCounts.value
            ? participatingUnreadCount.value
            : 0,
          activeOn: ['conversation_through_participating'],
          to: accountScopedRoute('conversation_participating'),
        },
        {
          name: 'Unattended',
          activeOn: ['conversation_through_unattended'],
          label: t('SIDEBAR.UNATTENDED_CONVERSATIONS'),
          icon: 'i-lucide-clock-alert',
          badgeCount: hasFilteredUnreadCounts.value
            ? unattendedUnreadCount.value
            : 0,
          to: accountScopedRoute('conversation_unattended'),
        },
        {
          name: 'Folders',
          label: t('SIDEBAR.CUSTOM_VIEWS_FOLDER'),
          icon: 'i-lucide-folder',
          activeOn: ['conversations_through_folders'],
          ...buildSortConfig(SIDEBAR_SORT_SECTIONS.FOLDERS),
          collapsible: true,
          showTreeLine: true,
          children: sortedFolders.value.map(view => ({
            name: `${view.name}-${view.id}`,
            label: view.name,
            badgeCount: hasFilteredUnreadCounts.value
              ? getFolderUnreadCount.value(view.id)
              : 0,
            to: accountScopedRoute('folder_conversations', { id: view.id }),
          })),
        },
        {
          name: 'Teams',
          label: t('SIDEBAR.TEAMS'),
          icon: 'i-lucide-users',
          activeOn: ['conversations_through_team'],
          ...buildSortConfig(SIDEBAR_SORT_SECTIONS.TEAMS),
          collapsible: true,
          showTreeLine: true,
          children: sortedTeams.value.map(team => ({
            name: `${team.name}-${team.id}`,
            label: team.name,
            badgeCount: getTeamUnreadCount.value(team.id),
            icon: team.icon
              ? h(EmojiIcon, {
                  value: team.icon,
                  color: team.icon_color,
                  class: 'size-3.5',
                })
              : undefined,
            to: accountScopedRoute('team_conversations', { teamId: team.id }),
          })),
        },
        {
          name: 'Channels',
          label: t('SIDEBAR.CHANNELS'),
          icon: 'i-lucide-mailbox',
          activeOn: ['conversation_through_inbox'],
          ...buildSortConfig(SIDEBAR_SORT_SECTIONS.CHANNELS),
          collapsible: true,
          showTreeLine: true,
          children: sortedInboxes.value.map(inbox => ({
            name: `${inbox.name}-${inbox.id}`,
            label: inbox.name,
            badgeCount: getInboxUnreadCount.value(inbox.id),
            icon: h(ChannelIcon, { inbox, class: 'size-[16px]' }),
            to: accountScopedRoute('inbox_dashboard', { inbox_id: inbox.id }),
            component: leafProps =>
              h(ChannelLeaf, {
                label: leafProps.label,
                active: leafProps.active,
                inbox,
                badgeCount: leafProps.badgeCount,
              }),
          })),
        },
        {
          name: 'Labels',
          label: t('SIDEBAR.LABELS'),
          icon: 'i-lucide-tag',
          activeOn: ['conversations_through_label'],
          ...buildSortConfig(SIDEBAR_SORT_SECTIONS.LABELS),
          collapsible: true,
          showTreeLine: true,
          children: sortedLabels.value.map(label => ({
            name: `${label.title}-${label.id}`,
            label: nomeDaEtiqueta(label.title),
            badgeCount: getLabelUnreadCount.value(label.id),
            icon: h('span', {
              class: `size-[8px] rounded-sm`,
              style: { backgroundColor: label.color },
            }),
            to: accountScopedRoute('label_conversations', {
              label: label.title,
            }),
          })),
        },
      ],
    },
    ...(captainEnabled.value
      ? [
          {
            name: 'Captain',
            icon: 'i-woot-captain',
            label: t('SIDEBAR.CAPTAIN'),
            activeOn: ['captain_assistants_create_index'],
            children: [
              {
                name: 'Overview',
                label: t('SIDEBAR.CAPTAIN_OVERVIEW'),
                activeOn: ['captain_assistants_overview_index'],
                to: accountScopedRoute('captain_assistants_index', {
                  navigationPath: 'captain_assistants_overview_index',
                }),
              },
              {
                name: 'FAQs',
                label: t('SIDEBAR.CAPTAIN_RESPONSES'),
                activeOn: [
                  'captain_assistants_responses_index',
                  'captain_assistants_faq_suggestions',
                ],
                to: accountScopedRoute('captain_assistants_index', {
                  navigationPath: 'captain_assistants_responses_index',
                }),
              },
              {
                name: 'Documents',
                label: t('SIDEBAR.CAPTAIN_DOCUMENTS'),
                activeOn: ['captain_assistants_documents_index'],
                to: accountScopedRoute('captain_assistants_index', {
                  navigationPath: 'captain_assistants_documents_index',
                }),
              },
              {
                name: 'Scenarios',
                label: t('SIDEBAR.CAPTAIN_SCENARIOS'),
                activeOn: ['captain_assistants_scenarios_index'],
                to: accountScopedRoute('captain_assistants_index', {
                  navigationPath: 'captain_assistants_scenarios_index',
                }),
              },
              {
                name: 'Playground',
                label: t('SIDEBAR.CAPTAIN_PLAYGROUND'),
                activeOn: ['captain_assistants_playground_index'],
                to: accountScopedRoute('captain_assistants_index', {
                  navigationPath: 'captain_assistants_playground_index',
                }),
              },
              {
                name: 'Inboxes',
                label: t('SIDEBAR.CAPTAIN_INBOXES'),
                activeOn: ['captain_assistants_inboxes_index'],
                to: accountScopedRoute('captain_assistants_index', {
                  navigationPath: 'captain_assistants_inboxes_index',
                }),
              },
              {
                name: 'Tools',
                label: hasCaptainMcpServers.value
                  ? t('SIDEBAR.CAPTAIN_TOOLS_AND_MCP')
                  : t('SIDEBAR.CAPTAIN_TOOLS'),
                activeOn: [
                  'captain_tools_index',
                  'captain_tools_installed',
                  'captain_tools_custom',
                  'captain_tools_explore',
                  'captain_mcp_servers_index',
                ],
                to: accountScopedRoute('captain_assistants_index', {
                  navigationPath: 'captain_tools_index',
                }),
              },
              {
                name: 'Settings',
                label: t('SIDEBAR.CAPTAIN_SETTINGS'),
                activeOn: [
                  'captain_assistants_settings_index',
                  'captain_assistants_settings_system_index',
                  'captain_assistants_settings_audience_index',
                  'captain_assistants_settings_schedule_index',
                  'captain_assistants_guidelines_index',
                  'captain_assistants_guardrails_index',
                ],
                to: accountScopedRoute('captain_assistants_index', {
                  navigationPath: 'captain_assistants_settings_index',
                }),
              },
            ],
          },
        ]
      : []),
    ...(isCallsAvailable.value
      ? [
          {
            name: 'Calls',
            label: t('LIGACAO_NO_PAINEL.PAGINA.MENU'),
            icon: 'i-lucide-phone',
            to: accountScopedRoute('calls_dashboard_index'),
            activeOn: ['calls_dashboard_index'],
          },
        ]
      : []),
    // #859 — Automações saiu das Configurações e virou item do menu principal. O
    // formulário antigo continua existindo como modo manual (automation_list).
    {
      name: 'Automacoes',
      label: t('AUTOMACOES.MENU'),
      icon: 'i-lucide-repeat',
      to: accountScopedRoute('automacoes_lista'),
      activeOn: [
        'automacoes_lista',
        'automacoes_nova',
        'automacoes_editar',
        'automation_list',
      ],
    },
    ...agentsSidebarItems({
      isVisible: autonomiaAgentsEnabled.value,
      journeyOn: agentsJourneyOn.value,
      t,
      accountScopedRoute,
    }),
    ...(vitrineOn.value
      ? [
          {
            name: 'FerramentasProntas',
            label: t('AGENTS.VITRINE.MENU'),
            icon: 'i-lucide-package-open',
            to: accountScopedRoute('autonomia_agents_vitrine'),
            activeOn: ['autonomia_agents_vitrine'],
          },
        ]
      : []),
    ...prospectingSidebarItems({
      isVisible: autonomiaProspectingEnabled.value,
      t,
      accountScopedRoute,
      novaOn: prospeccaoNovaOn.value,
      podeBuscar:
        isAdministrator.value || hasAnyPermission(['prospecting_manage']),
      // #3912 PR 2: a oferta, só para quem administra a conta sem a Prospecção.
      oferta: soAOfertaDaProspeccao(
        currentAccount.value(accountId.value),
        isAdministrator.value
      ),
    }),
    ...(autonomiaInsuranceEnabled.value
      ? [
          {
            name: 'Insurance',
            label: t('SIDEBAR.INSURANCE'),
            icon: 'i-lucide-shield-check',
            activeOn: [
              'autonomia_insurance_connections',
              'autonomia_insurance_agent',
            ],
            children: [
              {
                name: 'Insurance Connections',
                label: t('SIDEBAR.INSURANCE_CONNECTIONS'),
                to: accountScopedRoute('autonomia_insurance_connections'),
                activeOn: ['autonomia_insurance_connections'],
              },
              {
                name: 'Insurance Agent',
                label: t('SIDEBAR.INSURANCE_AGENT'),
                to: accountScopedRoute('autonomia_insurance_agent'),
                activeOn: ['autonomia_insurance_agent'],
              },
            ],
          },
        ]
      : []),
    {
      name: 'Contacts',
      label: t('SIDEBAR.CONTACTS'),
      icon: 'i-lucide-contact',
      children: [
        {
          name: 'All Contacts',
          label: t('SIDEBAR.ALL_CONTACTS'),
          to: accountScopedRoute(
            'contacts_dashboard_index',
            {},
            { page: 1, search: undefined }
          ),
          activeOn: ['contacts_dashboard_index', 'contacts_edit'],
        },
        {
          name: 'Active',
          label: t('SIDEBAR.ACTIVE'),
          to: accountScopedRoute('contacts_dashboard_active'),
          activeOn: ['contacts_dashboard_active'],
        },
        {
          name: 'Segments',
          icon: 'i-lucide-group',
          label: t('SIDEBAR.CUSTOM_VIEWS_SEGMENTS'),
          collapsible: true,
          showTreeLine: true,
          children: contactCustomViews.value.map(view => ({
            name: `${view.name}-${view.id}`,
            label: view.name,
            to: accountScopedRoute(
              'contacts_dashboard_segments_index',
              { segmentId: view.id },
              { page: 1 }
            ),
            activeOn: [
              'contacts_dashboard_segments_index',
              'contacts_edit_segment',
            ],
          })),
        },
        {
          name: 'Tagged With',
          icon: 'i-lucide-tag',
          label: t('SIDEBAR.TAGGED_WITH'),
          collapsible: true,
          showTreeLine: true,
          children: labels.value.map(label => ({
            name: `${label.title}-${label.id}`,
            label: nomeDaEtiqueta(label.title),
            icon: h('span', {
              class: `size-[8px] rounded-sm`,
              style: { backgroundColor: label.color },
            }),
            to: accountScopedRoute(
              'contacts_dashboard_labels_index',
              { label: label.title },
              { page: 1, search: undefined }
            ),
            activeOn: [
              'contacts_dashboard_labels_index',
              'contacts_edit_label',
            ],
          })),
        },
      ],
    },
    ...(showCrmSidebarEntry.value
      ? [
          {
            name: 'CRM',
            label: t('SIDEBAR.CRM'),
            icon: 'i-lucide-kanban-square',
            children: [
              ...(canViewCrm.value
                ? [
                    {
                      name: 'CRM Kanban',
                      label: t('SIDEBAR.CRM_KANBAN'),
                      to: accountScopedRoute('crm_kanban_index'),
                      activeOn: ['crm_kanban_index'],
                    },
                    ...(crmBookingGroup.value.length > 0
                      ? []
                      : [crmCalendarSidebarItem({ t, accountScopedRoute })]),
                  ]
                : []),
              ...crmBookingGroup.value,
              ...(canViewCrmReports.value
                ? [
                    {
                      name: 'CRM Dashboard',
                      label: t('SIDEBAR.CRM_DASHBOARD'),
                      to: accountScopedRoute('crm_dashboard_index'),
                      activeOn: ['crm_dashboard_index'],
                    },
                  ]
                : []),
              ...(canViewCrmTeamReports.value && crmAiEnabled.value
                ? [
                    {
                      name: 'CRM AI Usage',
                      label: t('CRM_AI_USAGE.HEADER.TITLE'),
                      to: accountScopedRoute('crm_ai_usage_index'),
                      activeOn: ['crm_ai_usage_index'],
                    },
                  ]
                : []),
              ...(canManageCrmSla.value
                ? [
                    {
                      name: 'CRM SLA',
                      label: t('SIDEBAR.CRM_SLA'),
                      to: accountScopedRoute('crm_sla_index'),
                      activeOn: ['crm_sla_index'],
                    },
                  ]
                : []),
            ],
          },
        ]
      : []),
    ...(currentRole.value === 'administrator'
      ? [
          {
            name: 'Financial',
            label: t('SIDEBAR.FINANCIAL'),
            icon: 'i-lucide-receipt',
            activeOn: [
              'autonomia_financial_subscription',
              'autonomia_financial_invoices',
            ],
            children: [
              {
                name: 'Subscription',
                label: t('SIDEBAR.FINANCIAL_SUBSCRIPTION'),
                to: accountScopedRoute('autonomia_financial_subscription'),
                activeOn: ['autonomia_financial_subscription'],
              },
              {
                name: 'Invoices',
                label: t('SIDEBAR.FINANCIAL_INVOICES'),
                to: accountScopedRoute('autonomia_financial_invoices'),
                activeOn: ['autonomia_financial_invoices'],
              },
            ],
          },
        ]
      : []),
    {
      name: 'Companies',
      label: t('SIDEBAR.COMPANIES'),
      icon: 'i-lucide-building-2',
      children: [
        {
          name: 'All Companies',
          label: t('SIDEBAR.ALL_COMPANIES'),
          to: accountScopedRoute(
            'companies_dashboard_index',
            {},
            { page: 1, search: undefined }
          ),
          activeOn: ['companies_dashboard_index', 'companies_dashboard_show'],
        },
      ],
    },
    {
      name: 'Reports',
      label: t('SIDEBAR.REPORTS'),
      icon: 'i-lucide-chart-spline',
      children: [
        {
          name: 'Report Overview',
          label: t('SIDEBAR.REPORTS_OVERVIEW'),
          to: accountScopedRoute('account_overview_reports'),
        },
        {
          name: 'Report Conversation',
          label: t('SIDEBAR.REPORTS_CONVERSATION'),
          to: accountScopedRoute('conversation_reports'),
        },
        ...reportRoutes.value,
        {
          name: 'Reports CSAT',
          label: t('SIDEBAR.CSAT'),
          to: accountScopedRoute('csat_reports'),
        },
        ...(slaFeatureEnabled.value
          ? [
              {
                name: 'Reports SLA',
                label: t('SIDEBAR.REPORTS_SLA'),
                to: accountScopedRoute('sla_reports'),
              },
            ]
          : []),
        {
          name: 'Reports Bot',
          label: t('SIDEBAR.REPORTS_BOT'),
          to: accountScopedRoute('bot_reports'),
        },
      ],
    },
    ...(seusPostsEnabled.value &&
    (isAdministrator.value || hasAnyPermission(POSTS_PERMISSIONS))
      ? [
          {
            name: 'SeusPosts',
            label: t('SEUS_POSTS.TITLE'),
            icon: 'i-lucide-layout-grid',
            to: accountScopedRoute('seus_posts_index'),
            activeOn: ['seus_posts_index'],
          },
        ]
      : []),
    {
      name: 'Campaigns',
      label: t('SIDEBAR.CAMPAIGNS'),
      icon: 'i-lucide-megaphone',
      // Links and QR codes follow email campaigns, before WhatsApp templates.
      // They require CRM, independently of the email add-on.
      children: withCampaignJourney(campaignJourneyMenu.value, [
        ...(emailCampaignEnabled.value
          ? [
              {
                name: 'Email Campaigns',
                label: t('SIDEBAR.EMAIL_CAMPAIGNS'),
                to: accountScopedRoute('campaigns_email_index'),
              },
            ]
          : []),
        ...(crmKanbanEnabled.value && canViewCampaigns.value
          ? [
              {
                name: 'Campaign Links and QR codes',
                label: t('CRM_KANBAN.TRACKED_LINKS.PAGE.TITLE'),
                to: accountScopedRoute('campaigns_tracked_links_index'),
                activeOn: ['campaigns_tracked_links_index'],
              },
            ]
          : []),
        ...(crmKanbanEnabled.value &&
        metaAdsHubEnabled.value &&
        (isAdministrator.value ||
          hasAnyPermission([
            META_ADS_VIEW_PERMISSION,
            META_ADS_MANAGE_PERMISSION,
          ]))
          ? [
              {
                name: 'Campaign Meta Ads',
                label: t('CRM_KANBAN.META_ADS_HUB.PAGE.TITLE'),
                to: accountScopedRoute('campaigns_meta_ads_index'),
                activeOn: ['campaigns_meta_ads_index'],
              },
            ]
          : []),
        whatsappTemplatesJourneyOn.value
          ? {
              name: 'Campaign WhatsApp Templates',
              label: t('SIDEBAR.CAMPAIGN_WHATSAPP_TEMPLATES'),
              to: accountScopedRoute('modelos_whatsapp_lista'),
              activeOn: MODELOS_WHATSAPP_ROTAS,
            }
          : {
              name: 'Campaign WhatsApp Templates',
              label: t('SIDEBAR.CAMPAIGN_WHATSAPP_TEMPLATES'),
              to: accountScopedRoute('campaigns_templates_index'),
              activeOn: ['campaigns_templates_index'],
            },
        {
          name: 'WhatsApp',
          label: t('SIDEBAR.WHATSAPP_OFFICIAL'),
          to: accountScopedRoute('campaigns_whatsapp_index'),
        },
        ...(whatsappApiCampaignsEnabled.value
          ? [
              {
                name: 'WhatsApp API',
                label: t('SIDEBAR.WHATSAPP_API'),
                to: accountScopedRoute('campaigns_whatsapp_api_index'),
              },
            ]
          : []),
        {
          name: 'Live chat',
          label: t('SIDEBAR.LIVE_CHAT'),
          to: accountScopedRoute('campaigns_livechat_index'),
        },
        {
          name: 'SMS',
          label: t('SIDEBAR.SMS'),
          to: accountScopedRoute('campaigns_sms_index'),
        },
        ...(emailCampaignEnabled.value && canViewCampaigns.value
          ? [
              {
                name: 'Campaign Management',
                label: t('SIDEBAR.CRM_CAMPAIGN_MANAGEMENT'),
                to: accountScopedRoute('crm_campaign_management_index'),
                activeOn: ['crm_campaign_management_index'],
              },
            ]
          : []),
      ]),
    },
    // Fidelidade (#3100): depois de Campanhas, sem flag. Vê o administrador ou quem tem fidelidade_view/_manage.
    ...(isAdministrator.value || hasAnyPermission(FIDELIDADE_PERMISSIONS)
      ? [
          {
            name: 'Fidelidade',
            label: t('FIDELIDADE.TITULO'),
            icon: 'i-lucide-gift',
            to: accountScopedRoute('fidelidade_index'),
            activeOn: [
              'fidelidade_index',
              'fidelidade_montar',
              'fidelidade_cupom_novo',
            ],
          },
        ]
      : []),
    // Central de Ajuda da plataforma (#501): a tela de leitura, aberta a todas as contas. O editor de
    // portais do Chatwoot saiu do menu: a Central é só leitura e o conteúdo vem do repositório.
    {
      name: 'CentralDeAjuda',
      label: t('SIDEBAR.HELP_CENTER.TITLE'),
      icon: 'i-lucide-library-big',
      to: accountScopedRoute('central_de_ajuda'),
      activeOn: [
        'central_de_ajuda',
        'central_de_ajuda_assunto',
        'central_de_ajuda_artigo',
      ],
    },
    {
      name: 'Settings',
      label: t('SIDEBAR.SETTINGS'),
      icon: 'i-lucide-bolt',
      children: [
        {
          name: 'Settings Account Settings',
          label: t('SIDEBAR.ACCOUNT_SETTINGS'),
          icon: 'i-lucide-briefcase',
          to: accountScopedRoute('general_settings_index'),
        },
        ...(autonomiaProspectingEnabled.value
          ? [
              {
                name: 'Settings Prospecting',
                label: t('SIDEBAR.PROSPECTING'),
                icon: 'i-lucide-search',
                activeOn: [
                  'settings_prospecting_index',
                  'autonomia_prospecting_settings',
                ],
                to: accountScopedRoute('settings_prospecting_index'),
              },
            ]
          : []),
        // {
        //   name: 'Settings Captain',
        //   label: t('SIDEBAR.CAPTAIN_AI'),
        //   icon: 'i-woot-captain',
        //   to: accountScopedRoute('captain_settings_index'),
        // },
        {
          name: 'Settings Agents',
          label: t('SIDEBAR.AGENTS'),
          icon: 'i-lucide-square-user',
          to: accountScopedRoute('agent_list'),
        },
        {
          name: 'Settings Teams',
          label: t('SIDEBAR.TEAMS'),
          icon: 'i-lucide-users',
          activeOn: [
            'settings_teams_list',
            'settings_teams_new',
            'settings_teams_finish',
            'settings_teams_add_agents',
            'settings_teams_show',
            'settings_teams_edit',
            'settings_teams_edit_members',
            'settings_teams_edit_finish',
          ],
          to: accountScopedRoute('settings_teams_list'),
        },
        ...(hasAdvancedAssignment.value
          ? [
              {
                name: 'Settings Agent Assignment',
                label: t('SIDEBAR.AGENT_ASSIGNMENT'),
                icon: 'i-lucide-user-cog',
                activeOn: [
                  'assignment_policy_index',
                  'agent_assignment_policy_index',
                  'agent_assignment_policy_create',
                  'agent_assignment_policy_edit',
                  'agent_capacity_policy_index',
                  'agent_capacity_policy_create',
                  'agent_capacity_policy_edit',
                  // A passagem (#1385) mora em Atribuição para o administrador.
                  'crm_handoff_settings_index',
                  'crm_handoff_settings_edit',
                ],
                to: accountScopedRoute('assignment_policy_index'),
              },
            ]
          : []),
        ...(showCrmHandoffEntry.value
          ? [
              {
                name: 'Settings CRM Handoff',
                label: t('ASSIGNMENT_POLICY.INDEX.CRM_HANDOFF.TITLE'),
                icon: 'i-lucide-user-cog',
                activeOn: [
                  'crm_handoff_settings_index',
                  'crm_handoff_settings_edit',
                ],
                to: accountScopedRoute('crm_handoff_settings_index'),
              },
            ]
          : []),
        {
          name: 'Settings Inboxes',
          label: canaisDeAtendimento.value
            ? t('CANAIS_DE_ATENDIMENTO.MENU')
            : t('SIDEBAR.INBOXES'),
          icon: 'i-lucide-inbox',
          activeOn: [
            'settings_inbox_list',
            'settings_inbox_show',
            'settings_inbox_new',
            'settings_inbox_finish',
            'settings_inboxes_page_channel',
            'settings_inboxes_add_agents',
          ],
          to: accountScopedRoute('settings_inbox_list'),
        },
        {
          name: 'Settings Templates',
          label: t('SIDEBAR.WHATSAPP_TEMPLATES'),
          icon: 'i-lucide-layout-template',
          to: accountScopedRoute('settings_templates'),
        },
        {
          name: 'Settings Labels',
          label: t('SIDEBAR.LABELS'),
          icon: 'i-lucide-tags',
          to: accountScopedRoute('labels_list'),
        },
        {
          name: 'Settings Custom Attributes',
          label: t('SIDEBAR.CUSTOM_ATTRIBUTES'),
          icon: 'i-lucide-code',
          to: accountScopedRoute('attributes_list'),
        },
        {
          name: 'Settings Agent Bots',
          label: t('SIDEBAR.AGENT_BOTS'),
          icon: 'i-lucide-bot',
          to: accountScopedRoute('agent_bots'),
        },
        {
          name: 'Settings Copilot',
          label: t('SIDEBAR.COPILOT'),
          icon: 'i-woot-captain',
          to: accountScopedRoute('copilot_settings_index'),
        },
        {
          name: 'Settings Macros',
          label: t('SIDEBAR.MACROS'),
          icon: 'i-lucide-toy-brick',
          to: accountScopedRoute('macros_wrapper'),
        },
        {
          name: 'Settings Canned Responses',
          label: t('SIDEBAR.CANNED_RESPONSES'),
          icon: 'i-lucide-message-square-quote',
          to: accountScopedRoute('canned_list'),
        },
        {
          name: 'Settings Integrations',
          label: t('SIDEBAR.INTEGRATIONS'),
          icon: 'i-lucide-blocks',
          to: accountScopedRoute('settings_applications'),
        },
        ...(hasDataImport.value
          ? [
              {
                name: 'Settings Data',
                label: t('SIDEBAR.DATA'),
                icon: 'i-lucide-database',
                to: accountScopedRoute('settings_data_imports'),
              },
            ]
          : []),
        {
          name: 'Settings Audit Logs',
          label: t('SIDEBAR.AUDIT_LOGS'),
          icon: 'i-lucide-briefcase',
          to: accountScopedRoute('auditlogs_list'),
        },
        {
          name: 'Settings Custom Roles',
          label: t('SIDEBAR.CUSTOM_ROLES'),
          icon: 'i-lucide-shield-plus',
          to: accountScopedRoute('custom_roles_list'),
          // Com funcoes_guiadas ligada, a lista nova (#2308) e a conversa guiada ficam marcadas no menu. Nomes de
          // listaPelaFlag.js, escritos aqui porque importar aquele arquivo traz a store para o menu.
          activeOn: [
            'funcoes_equipe_list',
            'funcoes_equipe_new',
            'funcoes_equipe_edit',
            'funcoes_equipe_duplicate',
          ],
        },
        {
          name: 'Conversation Workflow',
          label: t('SIDEBAR.CONVERSATION_WORKFLOW'),
          icon: 'i-lucide-workflow',
          to: accountScopedRoute('conversation_workflow_index'),
        },
        {
          name: 'Settings Security',
          label: t('SIDEBAR.SECURITY'),
          icon: 'i-lucide-shield',
          to: accountScopedRoute('security_settings_index'),
        },
        {
          name: 'Settings Billing',
          label: t('SIDEBAR.BILLING'),
          icon: 'i-lucide-credit-card',
          to: accountScopedRoute('billing_settings_index'),
        },
      ],
    },
  ];
  if (!navigationEnabled.value) return items;
  const result = items.filter(
    item => !['Contacts', 'Companies'].includes(item.name)
  );
  result.forEach(item => {
    if (item.children)
      item.children = item.children.filter(
        child => child.to?.name !== 'attributes_list'
      );
  });
  result.splice(
    items.findIndex(item => item.name === 'Contacts'),
    0,
    {
      name: 'Relationships',
      label: t('RELATIONSHIPS.TITLE'),
      icon: 'i-lucide-contact',
      to: accountScopedRoute('relationships_home'),
      activeOn: [
        'relationships_home',
        'relacionamentos_pessoa',
        'relacionamentos_empresa',
        'relacionamentos_trazer',
        'relacionamentos_renovacoes',
        'relacionamentos_resultados',
        'relationships_company_media',
        'attributes_list',
        'companies_dashboard_index',
        'companies_dashboard_show',
        'contacts_dashboard_index',
        'contacts_dashboard_active',
        'contacts_dashboard_segments_index',
        'contacts_dashboard_labels_index',
        'contacts_edit',
        'contacts_edit_segment',
        'contacts_edit_label',
      ],
    }
  );
  return result;
});
</script>

<template>
  <aside
    ref="gavetaRef"
    v-on-click-outside="[
      closeMobileSidebar,
      {
        ignore: [
          '#mobile-sidebar-launcher',
          '[data-popover-content]',
          '[data-popover-backdrop]',
        ],
      },
    ]"
    class="group/menu bg-n-background flex flex-col text-sm pb-px fixed top-0 ltr:left-0 rtl:right-0 h-full z-40 w-[200px] md:w-auto md:relative md:flex-shrink-0 md:ltr:translate-x-0 md:rtl:translate-x-0 ltr:border-r rtl:border-l border-n-weak"
    :class="[
      {
        'sidebar-branded': hasBrandedSidebar,
        'shadow-lg md:shadow-none': isMobileSidebarOpen,
        'max-md:!w-[min(85vw,20rem)] max-md:!z-50': forkMenuOn,
        'ltr:-translate-x-full rtl:translate-x-full': !isMobileSidebarOpen,
        'transition-transform duration-200 ease-out md:transition-[width]':
          !isResizing,
      },
    ]"
    :style="sidebarStyle"
    :inert="(isMobile && !isMobileSidebarOpen) || undefined"
    :role="gavetaModal ? 'dialog' : undefined"
    :aria-modal="gavetaModal ? 'true' : undefined"
    :aria-label="gavetaModal ? t('FORK_SIDEBAR.GAVETA') : undefined"
  >
    <section
      class="grid"
      :class="isEffectivelyCollapsed ? 'mt-3 mb-6 gap-4' : 'mt-2 mb-4 gap-2'"
    >
      <!-- #3661: no menu novo o topo é uma linha só, símbolo + nome da conta + Recolher (o botão vem do
        ForkSidebarNav por Teleport). Recolhido, sobra o símbolo, que abre o menu; trocar de conta fica no
        nome (aberto) e em "Alterar conta" no menu da foto. -->
      <div
        v-if="forkMenuOn"
        class="flex gap-1 items-center min-w-0"
        :class="isEffectivelyCollapsed ? 'justify-center px-1' : 'ps-3 pe-2'"
      >
        <SidebarAccountSwitcher
          v-if="!isEffectivelyCollapsed"
          em-linha
          class="flex-grow min-w-0"
          @show-create-account-modal="abrirCriarConta"
        />
        <div ref="topoDoMenu" class="contents" />
      </div>
      <div
        v-else
        class="flex gap-2 items-center min-w-0"
        :class="{
          'justify-center px-1': isEffectivelyCollapsed,
          'px-3': !isEffectivelyCollapsed,
        }"
      >
        <template v-if="isEffectivelyCollapsed">
          <SidebarAccountSwitcher
            is-collapsed
            @show-create-account-modal="abrirCriarConta"
          />
        </template>
        <template v-else>
          <SidebarAccountSwitcher
            class="flex-grow min-w-0"
            @show-create-account-modal="abrirCriarConta"
          />
        </template>
      </div>
      <!-- #2211: com a lista nova, a busca e o começo de conversa moram no topo da lista ("Escrever" na
        pessoa achada); a linha da busca e do lápis sai do menu. -->
      <div
        v-if="!listaNova"
        class="flex gap-2 min-w-0"
        :class="isEffectivelyCollapsed ? 'flex-col items-center' : 'px-2'"
      >
        <div
          v-if="hasCommandBarV2 && !isEffectivelyCollapsed"
          class="flex items-center w-full min-w-0 h-7 rounded-lg outline outline-1 outline-n-weak bg-n-button-color transition-all duration-100 ease-out"
        >
          <RouterLink
            :to="{ name: 'search' }"
            class="flex flex-grow gap-2 items-center px-2 py-1 min-w-0 h-7"
          >
            <span
              class="flex-shrink-0 i-lucide-search size-4 text-n-slate-10"
            />
            <span class="flex-grow min-w-0 truncate text-start text-n-slate-10">
              {{ t('COMBOBOX.SEARCH_PLACEHOLDER') }}
            </span>
          </RouterLink>
          <button
            type="button"
            class="flex-shrink-0 px-2 h-full text-xs tracking-wide whitespace-nowrap rounded-e-lg text-n-slate-10 hover:text-n-slate-12 hover:bg-n-alpha-2 dark:hover:bg-n-slate-9/30"
            :title="t('COMMAND_BAR.SEARCH_PLACEHOLDER')"
            @click="commandBar.open()"
          >
            {{ searchShortcut }}
          </button>
        </div>
        <RouterLink
          v-else-if="!isEffectivelyCollapsed"
          :to="{ name: 'search' }"
          class="flex gap-2 items-center px-2 py-1 w-full min-w-0 h-7 rounded-lg outline outline-1 outline-n-weak bg-n-button-color transition-all duration-100 ease-out"
        >
          <span class="flex-shrink-0 i-lucide-search size-4 text-n-slate-10" />
          <span class="flex-grow min-w-0 truncate text-start text-n-slate-10">
            {{ t('COMBOBOX.SEARCH_PLACEHOLDER') }}
          </span>
          <span
            class="hidden tracking-wide pointer-events-none select-none text-n-slate-10"
          >
            {{ searchShortcut }}
          </span>
        </RouterLink>
        <RouterLink
          v-else
          :to="{ name: 'search' }"
          class="flex items-center justify-center size-8 rounded-lg outline outline-1 outline-n-weak bg-n-button-color transition-all duration-100 ease-out hover:bg-n-alpha-2 dark:hover:bg-n-slate-9/30"
          :title="t('COMBOBOX.SEARCH_PLACEHOLDER')"
        >
          <span class="i-lucide-search size-4 text-n-slate-11" />
        </RouterLink>
        <ComposeConversation v-if="canStartConversation" align="start">
          <template #trigger="{ isOpen }">
            <Button
              data-guia="conversations-compose-new"
              icon="i-lucide-pen-line"
              color="slate"
              size="sm"
              class="dark:hover:!bg-n-slate-9/30"
              :class="[
                isEffectivelyCollapsed
                  ? '!size-8 !outline-n-weak !text-n-slate-11'
                  : '!h-7 !outline-n-weak !text-n-slate-11',
                { '!bg-n-alpha-2 dark:!bg-n-slate-9/30': isOpen },
              ]"
            />
          </template>
        </ComposeConversation>
      </div>
    </section>
    <ForkSidebarNav
      v-if="forkMenuOn"
      :itens="menuItems"
      :alvo-do-recolher="topoDoMenu"
      :gaveta-aberta="isMobile && isMobileSidebarOpen"
      @fechar="closeMobileSidebar"
    />
    <nav
      v-else
      ref="navRef"
      class="grid overflow-y-auto flex-grow gap-2 pb-5 sidebar-scrollbar min-w-0"
      :class="isEffectivelyCollapsed ? 'px-1' : 'px-2'"
    >
      <ul
        class="flex flex-col gap-1 m-0 list-none min-w-0"
        :class="{ 'items-center': isEffectivelyCollapsed }"
      >
        <SidebarGroup
          v-for="item in menuItems"
          :key="item.name"
          v-bind="item"
        />
      </ul>
    </nav>
    <section
      class="flex relative flex-col flex-shrink-0 gap-1 justify-between items-center"
    >
      <!-- Só no menu de sempre: o novo tem o próprio esmaecido (#4067). -->
      <div
        v-if="!forkMenuOn"
        class="sidebar-footer-fade pointer-events-none absolute inset-x-0 -top-[1.938rem] h-8 bg-n-background"
      />
      <SidebarChangelogCard
        v-if="
          isOnChatwootCloud &&
          !isACustomBrandedInstance &&
          !isEffectivelyCollapsed
        "
      />
      <SidebarChangelogButton
        v-if="
          isOnChatwootCloud &&
          !isACustomBrandedInstance &&
          isEffectivelyCollapsed
        "
      />
      <GuideSidebarEntry
        :is-collapsed="isEffectivelyCollapsed"
        :menu-novo="forkMenuOn"
      />
      <div
        class="flex-shrink-0 flex w-full z-50 gap-2 items-center border-t border-n-weak shadow-[0px_-2px_4px_0px_rgba(27,28,29,0.02)]"
        :class="[
          isEffectivelyCollapsed ? 'justify-center' : 'justify-between',
          forkMenuOn ? 'py-1' : 'py-1.5',
          forkMenuOn && !isEffectivelyCollapsed ? 'px-2' : 'px-1',
        ]"
      >
        <SidebarProfileMenu
          :is-collapsed="isEffectivelyCollapsed"
          :menu-novo="forkMenuOn"
          @open-key-shortcut-modal="abrirAtalhos"
          @abriu-fora="closeMobileSidebar"
        />
      </div>
    </section>
    <!-- Resize Handle (desktop only) -->
    <div
      class="hidden md:block absolute top-0 h-full w-1 cursor-col-resize z-40 ltr:right-0 rtl:left-0 group"
      @mousedown="onResizeStart"
      @touchstart="onResizeStart"
      @dblclick="onResizeHandleDoubleClick"
    >
      <div
        class="absolute top-0 h-full w-px ltr:right-0 rtl:left-0 bg-transparent group-hover:bg-n-brand transition-colors"
        :class="{ 'bg-n-brand': isResizing }"
      />
    </div>
  </aside>
</template>

<style scoped>
/* A lista de menus passa da altura da tela quando um grupo grande esta aberto.
   A barra fina avisa que da para rolar; escondida, parecia travada. */
.sidebar-scrollbar {
  /* Espaço reservado para a barra: o conteúdo não pula quando um grupo abre. */
  scrollbar-gutter: stable;
  scrollbar-width: thin;
  scrollbar-color: rgb(var(--slate-6)) transparent;
}

.sidebar-scrollbar::-webkit-scrollbar {
  width: 6px;
}

.sidebar-scrollbar::-webkit-scrollbar-track {
  background: transparent;
}

.sidebar-scrollbar::-webkit-scrollbar-thumb {
  background-color: rgb(var(--slate-6));
  border-radius: 3px;
}

.sidebar-scrollbar::-webkit-scrollbar-thumb:hover {
  background-color: rgb(var(--slate-8));
}

.sidebar-branded {
  border-color: rgb(255 255 255 / 14%);
}

.sidebar-branded :deep(.text-n-slate-12),
.sidebar-branded :deep(.text-n-slate-11) {
  color: rgb(255 255 255 / 92%) !important;
}

.sidebar-branded :deep(.text-n-slate-10),
.sidebar-branded :deep(.text-n-slate-9) {
  color: rgb(255 255 255 / 70%) !important;
}

.sidebar-branded :deep(.border-n-weak),
.sidebar-branded :deep(.outline-n-weak) {
  border-color: rgb(255 255 255 / 16%) !important;
  outline-color: rgb(255 255 255 / 16%) !important;
}

.sidebar-branded :deep(.bg-n-button-color),
.sidebar-branded :deep(.bg-n-alpha-1),
.sidebar-branded :deep(.bg-n-alpha-2),
.sidebar-branded :deep(.bg-n-solid-2),
.sidebar-branded :deep(.bg-n-solid-3) {
  background-color: rgb(255 255 255 / 8%) !important;
}

.sidebar-branded :deep(.hover\:bg-n-alpha-1:hover),
.sidebar-branded :deep(.hover\:bg-n-alpha-2:hover),
.sidebar-branded :deep(.hover\:bg-n-solid-2:hover),
.sidebar-branded :deep(.hover\:border-n-slate-7:hover) {
  background-color: rgb(255 255 255 / 12%) !important;
}

.sidebar-branded :deep(.active),
.sidebar-branded :deep(.router-link-active) {
  background-color: rgb(255 255 255 / 14%) !important;
  color: #fff !important;
}

.sidebar-branded :deep(.bg-n-brand),
.sidebar-branded :deep(.group-hover\:bg-n-brand) {
  background-color: rgb(255 255 255 / 70%) !important;
}

.sidebar-branded :deep(.text-n-brand),
.sidebar-branded :deep(.group-hover\:text-n-brand) {
  color: #fff !important;
}

.sidebar-branded :deep(.before\:bg-n-slate-4::before) {
  background-color: rgb(255 255 255 / 18%) !important;
}

.sidebar-branded :deep(.after\:border-n-slate-4::after) {
  border-color: rgb(255 255 255 / 18%) !important;
}

:global(.sidebar-branded-dropdown .n-dropdown-body) {
  background-color: var(--sidebar-background-color, #0b1e3f) !important;
  background-image: none !important;
  opacity: 1 !important;
  border-color: rgb(255 255 255 / 16%) !important;
  backdrop-filter: none !important;
  -webkit-backdrop-filter: none !important;
  box-shadow: 0 16px 40px rgb(0 0 0 / 24%) !important;
}

:global(.sidebar-branded-dropdown .n-dropdown-item > *) {
  color: rgb(255 255 255 / 88%) !important;
}

:global(.sidebar-branded-dropdown .n-dropdown-item svg),
:global(.sidebar-branded-dropdown .n-dropdown-item [class*='i-']) {
  color: rgb(255 255 255 / 70%) !important;
}

:global(.sidebar-branded-dropdown .n-dropdown-item > *:hover) {
  background-color: rgb(255 255 255 / 12%) !important;
  color: #fff !important;
}

:global(.sidebar-branded-dropdown hr),
:global(.sidebar-branded-dropdown .border-n-weak) {
  border-color: rgb(255 255 255 / 14%) !important;
}

:global(.sidebar-branded-dropdown hr),
:global(.sidebar-branded-dropdown .bg-n-strong) {
  background-color: rgb(255 255 255 / 14%) !important;
}

.sidebar-branded .sidebar-footer-fade {
  background-color: var(--sidebar-background-color) !important;
  background-image: none !important;
}
</style>
