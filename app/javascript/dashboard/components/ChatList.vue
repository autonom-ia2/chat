<script setup>
import {
  ref,
  unref,
  provide,
  computed,
  watch,
  onMounted,
  onBeforeUnmount,
  nextTick,
} from 'vue';
import { useNomeDaEtiqueta } from 'dashboard/composables/useNomeDaEtiqueta';
import { usePastaDoEmail } from 'dashboard/components-next/conversa-canal/email/pastaDoEmail';
import {
  filtroDoLinkDaLista,
  filtroDoLinkLigado,
  abaDoFiltroDoLink,
  statusDoFiltroDoLink,
  funilDoFiltroDoLink,
  abaDaListaComLink,
  chaveDaPaginaDaLista,
  useFiltrosDoLinkNaCaixa,
  useReleituraPeriodica,
} from 'dashboard/composables/chatlist/useFiltrosDoLinkNaCaixa';
import { cancelarReleituraDoFiltroDoLink } from 'dashboard/store/modules/conversations/actions';
import { fusoDaConta } from 'dashboard/helper/fusoDaConta';
import { useStore } from 'vuex';
import { useRoute, useRouter } from 'vue-router';
// #3147: "Ver todas" do detalhamento do relatório abre a lista com o filtro avançado no endereço (upstream #15832).
import { parseRouteFilters } from 'dashboard/helper/validations';
import {
  useMapGetter,
  useFunctionGetter,
} from 'dashboard/composables/store.js';

import ChatListHeader from './ChatListHeader.vue';
import ConversationList from './ConversationList.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import ConversationFilter from 'next/filter/ConversationFilter.vue';
import SaveCustomView from 'next/filter/SaveCustomView.vue';
import ChatTypeTabs from './widgets/ChatTypeTabs.vue';
import FunnelFilter from 'dashboard/components-next/Conversation/FunnelFilter.vue';
import ListaCabecalho from 'dashboard/components-next/Conversation/ListaDeConversas/ListaCabecalho.vue';
import ListaAbas from 'dashboard/components-next/Conversation/ListaDeConversas/ListaAbas.vue';
import ChipDoStatus from 'dashboard/components-next/Conversation/ListaDeConversas/ChipDoStatus.vue';
import ChipDoPeriodo from 'dashboard/components-next/Conversation/ListaDeConversas/periodo/ChipDoPeriodo.vue';
import BotaoDeGrupos from 'dashboard/components-next/Conversation/ListaDeConversas/BotaoDeGrupos.vue';
import EscolherAsDatas from 'dashboard/components-next/Conversation/ListaDeConversas/periodo/EscolherAsDatas.vue';
import ListaVaziaDoPeriodo from 'dashboard/components-next/Conversation/ListaDeConversas/periodo/ListaVaziaDoPeriodo.vue';
import { rotuloDoPeriodo } from 'dashboard/components-next/Conversation/ListaDeConversas/periodo/rotuloDoPeriodo';
import { useRelogioDaLista } from 'dashboard/components-next/Conversation/ListaDeConversas/useRelogioDaLista';
import { diaDaMensagem } from 'dashboard/components-next/conversa-canal/dataDaConversa';
import {
  PERIODO,
  PERIODOS_GUARDADOS,
  intervaloDoPeriodo,
  periodoLigado,
  ultimaMensagemEm,
} from 'dashboard/helper/periodoDaUltimaMensagem';
import CampoDaBusca from 'dashboard/components-next/Conversation/ListaDeConversas/busca/CampoDaBusca.vue';
import ResultadoDaBusca from 'dashboard/components-next/Conversation/ListaDeConversas/busca/ResultadoDaBusca.vue';
import { useBuscaDaLista } from 'dashboard/components-next/Conversation/ListaDeConversas/busca/useBuscaDaLista';
import { pedidoDeBusca } from 'dashboard/components-next/Conversation/ListaDeConversas/busca/atalhoDaBusca';
import { useListaNova } from 'dashboard/components-next/Conversation/ListaDeConversas/useListaNova';
import {
  fixadasNaFrente,
  useFixadasNaLista,
} from 'dashboard/components-next/Conversation/ListaDeConversas/fixar/useFixadasNaLista';
import FaixaDoWhatsapp from 'dashboard/components-next/conversa-canal/faixa-whatsapp/FaixaDoWhatsapp.vue';
import {
  FUNNEL_ALL,
  readFunnelChoice,
  writeFunnelChoice,
} from 'dashboard/composables/useFunnelFilterChoice';
import DeleteCustomViews from 'dashboard/routes/dashboard/customviews/DeleteCustomViews.vue';
import ConversationBulkActions from './widgets/conversation/conversationBulkActions/Index.vue';
import TeleportWithDirection from 'dashboard/components-next/TeleportWithDirection.vue';
import ConversationResolveAttributesModal from 'dashboard/components-next/ConversationWorkflow/ConversationResolveAttributesModal.vue';

import { useUISettings } from 'dashboard/composables/useUISettings';
import { useAlert } from 'dashboard/composables';
import { useBulkActions } from 'dashboard/composables/chatlist/useBulkActions';
import { declararContexto } from 'dashboard/composables/useContextoDaTela';
import { useConversationStatsRefetch } from 'dashboard/composables/chatlist/useConversationStatsRefetch';
import { usePrimeiraConversaDoGuia } from 'dashboard/composables/chatlist/usePrimeiraConversaDoGuia';
import { useFilter } from 'shared/composables/useFilter';
import { useTrack } from 'dashboard/composables';
import { useI18n } from 'vue-i18n';
import {
  useCamelCase,
  useSnakeCase,
} from 'dashboard/composables/useTransformKeys';
import { useEmitter } from 'dashboard/composables/emitter';
import {
  CMD_MARK_UNREAD,
  CMD_SWITCH_TAB,
} from 'dashboard/helper/commandbar/events';
import { useConversationRequiredAttributes } from 'dashboard/composables/useConversationRequiredAttributes';

import { emitter } from 'shared/helpers/mitt';
import { BUS_EVENTS } from 'shared/constants/busEvents';

import wootConstants from 'dashboard/constants/globals';
import advancedFilterOptions from './widgets/conversation/advancedFilterItems';
import filterQueryGenerator from '../helper/filterQueryGenerator.js';
import languages from 'dashboard/components/widgets/conversation/advancedFilterItems/languages';
import countries from 'shared/constants/countries';
import { generateValuesForEditCustomViews } from 'dashboard/helper/customViewsHelper';
import { useConversationRoutePath } from 'dashboard/composables/useConversationRoutePath';
import {
  getUserPermissions,
  filterItemsByPermission,
} from 'dashboard/helper/permissionsHelper.js';
import { matchesFilters } from '../store/modules/conversations/helpers/filterHelpers';
import { isAssignedToUser } from 'dashboard/helper/assigneeHelper';
import {
  isLastMessageSort,
  sortComparator,
  filterPeloFiltroDoLink,
} from '../store/modules/conversations/helpers';
import { CONVERSATION_EVENTS } from '../helper/AnalyticsHelper/events';
import { ASSIGNEE_TYPE_TAB_PERMISSIONS } from 'dashboard/constants/permissions.js';

const props = defineProps({
  conversationInbox: { type: [String, Number], default: 0 },
  teamId: { type: [String, Number], default: 0 },
  label: { type: String, default: '' },
  conversationType: { type: String, default: '' },
  foldersId: { type: [String, Number], default: 0 },
  showConversationList: { default: true, type: Boolean },
  isOnExpandedLayout: { default: false, type: Boolean },
});

const emit = defineEmits(['conversationLoad']);
const { uiSettings, updateUISettings } = useUISettings();
const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const store = useStore();
const { buildConversationListPath } = useConversationRoutePath();

const resolveAttributesModalRef = ref(null);

const activeAssigneeTab = ref(wootConstants.ASSIGNEE_TYPE.ME);
const activeStatus = ref(wootConstants.STATUS_TYPE.OPEN);
const sortOptions = useMapGetter('getConversationSortOptions');
const accountUIFlags = useMapGetter('accounts/getUIFlags');
const activeSortBy = ref(wootConstants.SORT_BY_TYPE.LAST_ACTIVITY_AT_DESC);
const showAdvancedFilters = ref(false);
// chatsOnView is to store the chats that are currently visible on the screen,
// which mirrors the conversationList.
const chatsOnView = ref([]);
const foldersQuery = useMapGetter('getAppliedConversationFiltersQuery');
const showAddFoldersModal = ref(false);
const showDeleteFoldersModal = ref(false);
const appliedFilter = ref([]);
const advancedFilterTypes = ref(
  advancedFilterOptions.map(filter => ({
    ...filter,
    attributeName: t(`FILTER.ATTRIBUTES.${filter.attributeI18nKey}`),
  }))
);

const currentUser = useMapGetter('getCurrentUser');
const chatLists = useMapGetter('getFilteredConversations');
const mineChatsList = useMapGetter('getMineChats');
const allChatList = useMapGetter('getAllStatusChats');
const unAssignedChatsList = useMapGetter('getUnAssignedChats');
const participatingChatsList = useMapGetter('getParticipatingChats');
const chatListLoading = useMapGetter('getChatListLoadingStatus');
const activeInbox = useMapGetter('getSelectedInbox');
const conversationStats = useMapGetter('conversationStats/getStats');
const appliedFilters = useMapGetter('getAppliedConversationFiltersV2');
const appliedContactFilter = useMapGetter('getAppliedContactFilter');
const folders = useMapGetter('customViews/getConversationCustomViews');
const agentList = useMapGetter('agents/getAgents');
const teamsList = useMapGetter('teams/getTeams');
const inboxesList = useMapGetter('inboxes/getInboxes');
const campaigns = useMapGetter('campaigns/getAllCampaigns');
const labels = useMapGetter('labels/getLabels');
const { nomeDe: nomeDaEtiqueta } = useNomeDaEtiqueta();
const currentAccountId = useMapGetter('getCurrentAccountId');
const getAccount = useMapGetter('accounts/getAccount');
// #3151: filtro de data da pasta no fuso da conta, como no servidor.
const fusoDosFiltros = computed(() =>
  fusoDaConta(getAccount.value(currentAccountId.value))
);

// Filtro "Funil" (multifunil #1150): id do funil, "none" (Sem assunto) ou vazio (todos os meus). Lembrado por conta e
// pessoa; vale para todas as listas de conversa.
const isCrmEnabled = window.globalConfig?.CRM_KANBAN_ENABLED === 'true';
const crmPipelineId = ref(
  isCrmEnabled
    ? readFunnelChoice(currentAccountId.value, currentUser.value?.id)
    : FUNNEL_ALL
);
// We can't useFunctionGetter here since it needs to be called on setup?
const getTeamFn = useMapGetter('teams/getTeam');
const getConversationById = useMapGetter('getConversationById');

const {
  selectedConversations,
  selectedInboxes,
  selectConversation,
  deSelectConversation,
  selectAllConversations,
  resetBulkActions,
  isConversationSelected,
  onAssignAgent,
  onAssignLabels,
  onRemoveLabels,
} = useBulkActions();

// #934 — a seleção e os filtros aplicados vão ao Guia. O id da conversa é o número que a tela mostra.
declararContexto({
  selecionados: () => ({
    recurso: 'conversations',
    ids: selectedConversations.value,
  }),
  filtros: () =>
    Object.fromEntries(
      appliedFilters.value.map(({ attributeKey, values }) => [
        attributeKey,
        [values].flat().map(valor => valor?.id ?? valor),
      ])
    ),
});

const {
  initializeStatusAndAssigneeFilterToModal,
  initializeInboxTeamAndLabelFilterToModal,
} = useFilter({
  filteri18nKey: 'FILTER',
  attributeModel: 'conversation_attribute',
});

const { checkMissingAttributes } = useConversationRequiredAttributes();

// computed

const hasAppliedFilters = computed(() => {
  return appliedFilters.value.length !== 0;
});

const activeFolder = computed(() => {
  if (props.foldersId) {
    const activeView = folders.value.filter(
      view => view.id === Number(props.foldersId)
    );
    const [firstValue] = activeView;
    return firstValue;
  }
  return undefined;
});

const getContact = useMapGetter('contacts/getContact');
const folderContactId = useMapGetter('customViews/getActiveFolderContactId');

const activeFolderName = computed(() => {
  return activeFolder.value?.name;
});

const hasActiveFolders = computed(() => {
  return Boolean(activeFolder.value && props.foldersId !== 0);
});

const hasAppliedFiltersOrActiveFolders = computed(() => {
  return hasAppliedFilters.value || hasActiveFolders.value;
});

const currentUserDetails = computed(() => {
  const { id, name } = currentUser.value;
  return { id, name };
});

const userPermissions = computed(() => {
  return getUserPermissions(currentUser.value, currentAccountId.value);
});

// #2202: a lista nova (chave lista_quem_espera).
const listaNova = useListaNova();
// #3901: nas abas novas, contagem que não é da visão na tela (trocou o período ou falhou) aparece como "—", nunca
// "0" nem o número da visão anterior.
const contagemDaAba = countKey => {
  const { atual, [countKey]: numero } = conversationStats.value;
  if (!listaNova.value) return numero || 0;
  return atual ? (numero ?? null) : null;
};
const assigneeTabItems = computed(() => {
  return filterItemsByPermission(
    ASSIGNEE_TYPE_TAB_PERMISSIONS,
    userPermissions.value,
    item => item.permissions
  ).map(({ key, count: countKey }) => ({
    key,
    name: t(`CHAT_LIST.ASSIGNEE_TYPE_TABS.${key}`),
    count: contagemDaAba(countKey),
  }));
});

// "Em que participo" abre na aba Todos (#1150): a conversa em que a pessoa participa costuma estar com outra pessoa.
// Quem só lê (#1800) não tem "Minhas": abre na primeira aba que tem.
function defaultAssigneeTab() {
  const { PARTICIPATING } = wootConstants.CONVERSATION_TYPE;
  const { ALL, ME } = wootConstants.ASSIGNEE_TYPE;
  const keys = assigneeTabItems.value.map(item => item.key);
  if (!keys.includes(ME)) return keys[0] || ME;
  return props.conversationType === PARTICIPATING && keys.includes(ALL)
    ? ALL
    : ME;
}

// #1809: Spam e Lixeira da caixa de e-mail (a pasta vem do endereço, ?pasta=).
const { pasta: pastaDoEmail, versao: versaoDasPastas } = usePastaDoEmail();

// #1883: filtros pelo link do Números (?da_ia=1, ?esperando_min=30) e de Seus posts (?desde_dias=30, #2209, e
// ?quis_comprar=55, #4010). No Spam e na Lixeira a pasta manda; com filtro avançado ou pasta salva, a lista vem de
// outro pedido e eles não valem.
const {
  daIa: daIaDoLink,
  esperandoMin: esperandoDoLink,
  noFunil: noFunilDoLink,
  desdeDias: desdeDiasDoLink,
  quisComprar: quisComprarDoLink,
  assinatura: assinaturaDoLink,
  limparTudo: limparTudoDoLink,
  irParaALista,
} = useFiltrosDoLinkNaCaixa();
const idsDoFiltroDoLink = useMapGetter('getIdsDoFiltroDoLink');
const filtroDoLink = computed(() =>
  filtroDoLinkDaLista({
    daIa: daIaDoLink.value,
    esperandoMin: esperandoDoLink.value,
    noFunil: noFunilDoLink.value,
    desdeDias: desdeDiasDoLink.value,
    quisComprar: quisComprarDoLink.value,
    pasta: pastaDoEmail.value,
    filtroAvancado: hasAppliedFiltersOrActiveFolders.value,
  })
);
// #1999: sem a aba "Todas", a lista do link junta as abas da pessoa (o servidor corta pelas permissões dela), e as abas
// somem enquanto o link está ligado, porque a lista é a do link.
const abaDaLista = computed(() =>
  abaDaListaComLink(
    filtroDoLink.value,
    assigneeTabItems.value.map(item => item.key),
    activeAssigneeTab.value,
    wootConstants.ASSIGNEE_TYPE.ALL
  )
);
const listaJuntaDoLink = computed(
  () => abaDaLista.value !== activeAssigneeTab.value
);

const showAssigneeInConversationCard = computed(() => {
  return (
    hasAppliedFiltersOrActiveFolders.value ||
    abaDaLista.value === wootConstants.ASSIGNEE_TYPE.ALL
  );
});

// A página e o fim da lista seguem a aba que a lista pede (#1999), onde a resposta grava o avanço.
const currentPageFilterKey = computed(() =>
  chaveDaPaginaDaLista(hasAppliedFiltersOrActiveFolders.value, abaDaLista.value)
);

const inbox = useFunctionGetter('inboxes/getInbox', activeInbox);
const currentPage = useFunctionGetter(
  'conversationPage/getCurrentPageFilter',
  abaDaLista
);
const currentFiltersPage = useFunctionGetter(
  'conversationPage/getCurrentPageFilter',
  currentPageFilterKey
);
const hasCurrentPageEndReached = useFunctionGetter(
  'conversationPage/getHasEndReached',
  currentPageFilterKey
);

const conversationCustomAttributes = useFunctionGetter(
  'attributes/getAttributesByModel',
  'conversation_attribute'
);

// Antes de montar, a aba ainda é "Minhas", que quem só lê não tem (#1800). Com a lista junta do link (#1999), a aba
// "Todas" que a pessoa não tem: sem contagem, a paginação segue a página gravada.
const activeAssigneeTabCount = computed(
  () =>
    assigneeTabItems.value.find(item => item.key === abaDaLista.value)?.count ||
    0
);

const conversationListPagination = computed(() => {
  const conversationsPerPage = 25;
  const hasChatsOnView =
    chatsOnView.value &&
    Array.isArray(chatsOnView.value) &&
    !chatsOnView.value.length;
  const isNoFiltersOrFoldersAndChatListNotEmpty =
    !hasAppliedFiltersOrActiveFolders.value && hasChatsOnView;
  const isUnderPerPage =
    chatsOnView.value.length < conversationsPerPage &&
    activeAssigneeTabCount.value < conversationsPerPage &&
    activeAssigneeTabCount.value > chatsOnView.value.length;

  if (isNoFiltersOrFoldersAndChatListNotEmpty && isUnderPerPage) {
    return 1;
  }

  return currentPage.value + 1;
});
// #1999: com o filtro do link, o funil da lista vem do link; o escolhido na caixa não é tocado.
const funilDaLista = computed(() =>
  funilDoFiltroDoLink(filtroDoLink.value, crmPipelineId.value, FUNNEL_ALL)
);
// #1999: com o filtro do link, a caixa abre em "Todas" (se a pessoa tem) e em "Abertas", para bater com o número do
// Números. "Ver conversas" de Seus posts (#2209) abre em "Todas" e em todos os status.
function abaAoAbrir() {
  const abas = assigneeTabItems.value.map(item => item.key);
  const todas = wootConstants.ASSIGNEE_TYPE.ALL;
  return (
    abaDoFiltroDoLink(filtroDoLink.value, abas, todas) || defaultAssigneeTab()
  );
}
// A conversa aberta fica na lista filtrada enquanto estiver aberta.
const conversaAberta = useMapGetter('getSelectedChat');
// Saindo da caixa, nenhuma releitura agendada roda por baixo.
onBeforeUnmount(cancelarReleituraDoFiltroDoLink);
const temFiltroDoLink = computed(() => filtroDoLinkLigado(filtroDoLink.value));
// #2202: com a chave lista_quem_espera, o topo novo ("Recentes ▾", "Filtrar ▾", abas
// Minhas · Para pegar · Todas). Filtro avançado, pasta salva, escopo de contato, filtro do link e pastas
// do e-mail continuam no topo de sempre, que já mostra e limpa o filtro do jeito dele.
const cabecalhoNovo = ref(null);
const usaCabecalhoNovo = computed(
  () =>
    listaNova.value &&
    !hasAppliedFiltersOrActiveFolders.value &&
    !appliedContactFilter.value &&
    !temFiltroDoLink.value &&
    !pastaDoEmail.value
);
// Fora das abertas (resolvidas, adiadas, pendentes, todos os status), o chip mostra o status e volta.
const mostraChipDoStatus = computed(
  () =>
    usaCabecalhoNovo.value &&
    activeStatus.value !== wootConstants.STATUS_TYPE.OPEN
);
const voltarParaAbertas = () => cabecalhoNovo.value?.voltarParaAbertas();
// O painel que as abas da lista nova controlam (aria-controls).
const PAINEL_DA_LISTA = 'lista-de-conversas-painel';
// A lista só é o painel das abas quando as abas novas aparecem.
const listaComAbas = computed(
  () =>
    listaNova.value &&
    !hasAppliedFiltersOrActiveFolders.value &&
    !listaJuntaDoLink.value
);
const VAZIA_POR_ABA = { me: 'MINHAS', unassigned: 'PARA_PEGAR', all: 'TODAS' };
// A lista vazia fala do status antes da aba: em "Pendentes", não adianta dizer "nada para pegar".
const VAZIA_POR_STATUS = {
  resolved: 'RESOLVIDAS',
  snoozed: 'ADIADAS',
  pending: 'PENDENTES',
  all: 'TODOS_OS_STATUS',
};
const textoDaListaVazia = computed(() => {
  if (!usaCabecalhoNovo.value) return t('CHAT_LIST.LIST.404');
  const chave =
    VAZIA_POR_STATUS[activeStatus.value] || VAZIA_POR_ABA[abaDaLista.value];
  return chave
    ? t(`LISTA_DE_CONVERSAS.VAZIA.${chave}`)
    : t('CHAT_LIST.LIST.404');
});
const tituloDoFiltroDoLink = computed(() => {
  const { daIa, esperandoMin: n, desdeDias, quisComprar } = filtroDoLink.value;
  if (quisComprar)
    return t('FORK_CONVERSATION_LIST.FILTRO_DO_LINK.QUIS_COMPRAR');
  if (!daIa && !n) {
    return t('FORK_CONVERSATION_LIST.FILTRO_DO_LINK.DESDE_DIAS', {
      n: desdeDias,
    });
  }
  if (daIa && n) {
    return t('FORK_CONVERSATION_LIST.FILTRO_DO_LINK.DA_IA_ESPERANDO', { n });
  }
  if (daIa) return t('FORK_CONVERSATION_LIST.FILTRO_DO_LINK.DA_IA');
  return t('FORK_CONVERSATION_LIST.FILTRO_DO_LINK.ESPERANDO', { n });
});

// #3901: filtro "Última mensagem" (só na lista nova). Hoje, 7 e 30 dias ficam guardados por pessoa; as datas
// escolhidas valem até sair da tela. O período vai ao servidor no fuso das datas do painel e muda também as contagens
// das abas.
const periodo = ref(PERIODO.QUALQUER);
// O dia de hoje no fuso, lido do relógio da lista: muda uma vez por dia, e só então "Hoje", 7 e 30 dias andam junto
// (quem deixa o painel aberto na virada do dia não fica preso no dia de ontem).
const relogioDaLista = useRelogioDaLista();
const hojeDaLista = computed(() =>
  usaCabecalhoNovo.value && periodoLigado(periodo.value)
    ? diaDaMensagem(relogioDaLista.value, fusoDosFiltros.value)
    : ''
);
const intervaloDaLista = computed(() =>
  hojeDaLista.value
    ? intervaloDoPeriodo(
        periodo.value,
        Math.floor(Date.now() / 1000),
        fusoDosFiltros.value
      )
    : null
);
const filtroDoPeriodo = computed(() =>
  intervaloDaLista.value
    ? {
        ultimaMensagemDe: intervaloDaLista.value.de,
        ultimaMensagemAte: intervaloDaLista.value.ate,
        fuso: fusoDosFiltros.value,
      }
    : // Sem período, as três chaves vão vazias: o filtro da lista no store é somado, não trocado, e as datas antigas
      // continuariam indo ao servidor depois do ✕.
      {
        ultimaMensagemDe: undefined,
        ultimaMensagemAte: undefined,
        fuso: undefined,
      }
);
// O card diz "escreveu de novo hoje" quando a espera começou antes do período.
provide(
  'inicioDoPeriodo',
  computed(() => intervaloDaLista.value?.de || null)
);
const mostraChipDoPeriodo = computed(
  () => usaCabecalhoNovo.value && periodoLigado(periodo.value)
);
// #3943: em "Quem espera", grupo, lista de transmissão e canal do WhatsApp ficam de fora (o servidor filtra e conta, e
// a lista ao vivo segue a mesma regra). "Mostrar grupos" traz de volta e fica guardado por pessoa. O servidor conta os
// grupos nos dois casos, e o botão só aparece quando há algum. Nas outras ordens, semGrupos é undefined: nada é pedido.
const mostrarGrupos = ref(false);
const naOrdemDeEspera = computed(
  () =>
    usaCabecalhoNovo.value &&
    activeSortBy.value === wootConstants.SORT_BY_TYPE.WAITING_SINCE_ASC
);
const semGrupos = computed(() =>
  naOrdemDeEspera.value ? !mostrarGrupos.value : undefined
);
const mostraBotaoDeGrupos = computed(
  () => naOrdemDeEspera.value && conversationStats.value.grupos?.all > 0
);
// Os desta aba, só com a contagem da visão que está na tela.
const gruposEscondidosNaAba = computed(() =>
  semGrupos.value && conversationStats.value.atual
    ? conversationStats.value.grupos?.[abaDaLista.value] || 0
    : 0
);
const mostraLinhaDeChips = computed(
  () =>
    mostraChipDoStatus.value ||
    mostraChipDoPeriodo.value ||
    mostraBotaoDeGrupos.value
);

const conversationFilters = computed(() => {
  return {
    inboxId: props.conversationInbox ? props.conversationInbox : undefined,
    assigneeType: abaDaLista.value,
    // #1809: Spam e Lixeira resolvem a conversa; dentro da pasta, todos os status.
    status: pastaDoEmail.value ? 'all' : activeStatus.value,
    sortBy: activeSortBy.value,
    page: conversationListPagination.value,
    labels: props.label ? [props.label] : undefined,
    teamId: props.teamId || undefined,
    conversationType: props.conversationType || undefined,
    crmPipelineId: (isCrmEnabled && funilDaLista.value) || undefined,
    pasta: pastaDoEmail.value || undefined,
    ...filtroDoLink.value,
    ...filtroDoPeriodo.value,
    // Sempre presente: o filtro da lista no store é somado, não trocado.
    semGrupos: semGrupos.value,
  };
});

const activeTeam = computed(() => {
  if (props.teamId) {
    return getTeamFn.value(props.teamId);
  }
  return {};
});

const pageTitle = computed(() => {
  if (pastaDoEmail.value) {
    return t(`CONVERSA_CANAL.EMAIL.PASTA.${pastaDoEmail.value.toUpperCase()}`);
  }
  if (temFiltroDoLink.value) {
    return tituloDoFiltroDoLink.value;
  }
  if (hasAppliedFilters.value) {
    return t('CHAT_LIST.TAB_HEADING');
  }
  if (inbox.value.name) {
    return inbox.value.name;
  }
  if (activeTeam.value.name) {
    return activeTeam.value.name;
  }
  if (props.label) {
    return `#${nomeDaEtiqueta(props.label)}`;
  }
  if (props.conversationType === wootConstants.CONVERSATION_TYPE.MENTION) {
    return t('CHAT_LIST.MENTION_HEADING');
  }
  if (
    props.conversationType === wootConstants.CONVERSATION_TYPE.PARTICIPATING
  ) {
    return t('FORK_CONVERSATION_LIST.PARTICIPATING');
  }
  if (props.conversationType === wootConstants.CONVERSATION_TYPE.UNATTENDED) {
    return t('CHAT_LIST.UNATTENDED_HEADING');
  }
  if (hasActiveFolders.value) {
    return activeFolder.value.name;
  }
  return t('CHAT_LIST.TAB_HEADING');
});

function filterByAssigneeTab(conversations) {
  if (abaDaLista.value === wootConstants.ASSIGNEE_TYPE.ME) {
    return conversations.filter(c =>
      isAssignedToUser(c, currentUser.value?.id)
    );
  }
  if (abaDaLista.value === wootConstants.ASSIGNEE_TYPE.UNASSIGNED) {
    return conversations.filter(c => !c.meta?.assignee);
  }
  return [...conversations];
}

// #3363: as conversas que a pessoa fixou, no topo da lista dela.
const { fixadas } = useFixadasNaLista({
  recomecarPaginas: () => {
    const filtrosAbertos = showAdvancedFilters.value;
    store.dispatch('invalidateConversationListRequests');
    store.dispatch('conversationPage/reset');
    // eslint-disable-next-line no-use-before-define
    loadMoreConversations();
    // Pedir a lista fecha o painel de filtros; aqui a pessoa pode estar no meio dele.
    showAdvancedFilters.value = filtrosAbertos;
  },
});

const conversationList = computed(() => {
  let localConversationList = [];

  if (!hasAppliedFiltersOrActiveFolders.value) {
    const filters = conversationFilters.value;
    if (
      props.conversationType === wootConstants.CONVERSATION_TYPE.PARTICIPATING
    ) {
      localConversationList = filterByAssigneeTab(
        participatingChatsList.value(filters)
      );
    } else if (abaDaLista.value === 'me') {
      localConversationList = [...mineChatsList.value(filters)];
    } else if (abaDaLista.value === 'unassigned') {
      localConversationList = [...unAssignedChatsList.value(filters)];
    } else {
      localConversationList = [...allChatList.value(filters)];
    }
    localConversationList = filterPeloFiltroDoLink(
      localConversationList,
      filtroDoLinkLigado(filters),
      idsDoFiltroDoLink.value,
      conversaAberta.value?.id
    );
  } else {
    localConversationList = [...chatLists.value];
  }

  if (activeFolder.value) {
    const { payload } = activeFolder.value.query;
    localConversationList = localConversationList.filter(conversation => {
      return matchesFilters(conversation, payload, fusoDosFiltros.value);
    });
  }

  if (
    !hasAppliedFiltersOrActiveFolders.value &&
    (activeSortBy.value === wootConstants.SORT_BY_TYPE.UNREAD ||
      isLastMessageSort(activeSortBy.value))
  ) {
    localConversationList.sort((a, b) =>
      sortComparator(a, b, activeSortBy.value)
    );
  }

  // O histórico de um contato segue a ordem do tempo, a mesma das setas de anterior e próxima.
  return appliedContactFilter.value
    ? localConversationList
    : fixadasNaFrente(localConversationList, fixadas.value);
});

const listaVazia = computed(
  () => !chatListLoading.value && !conversationList.value.length
);

const showEndOfListMessage = computed(() => {
  return !!(
    conversationList.value.length &&
    hasCurrentPageEndReached.value &&
    !chatListLoading.value
  );
});

const allConversationsSelected = computed(() => {
  return (
    conversationList.value.length === selectedConversations.value.length &&
    conversationList.value.every(el =>
      selectedConversations.value.includes(el.id)
    )
  );
});

const uniqueInboxes = computed(() => {
  return [...new Set(selectedInboxes.value)];
});

// ---------------------- Methods -----------------------
function setFiltersFromUISettings() {
  const { conversations_filter_by: filterBy = {} } = uiSettings.value;
  const { status, order_by: orderBy } = filterBy;
  activeStatus.value = status || wootConstants.STATUS_TYPE.OPEN;
  activeSortBy.value = sortOptions.value.includes(orderBy)
    ? orderBy
    : wootConstants.SORT_BY_TYPE.LAST_ACTIVITY_AT_DESC;
  periodo.value = PERIODOS_GUARDADOS.includes(filterBy.ultima_mensagem)
    ? filterBy.ultima_mensagem
    : PERIODO.QUALQUER;
  mostrarGrupos.value = filterBy.mostrar_grupos === true;
}

function emitConversationLoaded() {
  emit('conversationLoad');
}

function fetchFilteredConversations(payload) {
  payload = useSnakeCase(payload);
  let page = currentFiltersPage.value + 1;
  store
    .dispatch('fetchFilteredConversations', {
      queryData: filterQueryGenerator(payload),
      page,
      sortBy: activeSortBy.value,
    })
    .catch(() => useAlert(t('CHAT_LIST.FETCH_ERROR')))
    // emit even on failure so a deep-linked conversation still loads via
    // fetchConversationIfUnavailable
    .finally(emitConversationLoaded);

  showAdvancedFilters.value = false;
}

function fetchSavedFilteredConversations(payload) {
  payload = useSnakeCase(payload);
  let page = currentFiltersPage.value + 1;
  store
    .dispatch('fetchFilteredConversations', {
      queryData: payload,
      page,
      sortBy: activeSortBy.value,
    })
    .catch(() => useAlert(t('CHAT_LIST.FETCH_ERROR')))
    .finally(emitConversationLoaded);
}

function onApplyFilter(payload) {
  payload = useSnakeCase(payload);
  showAdvancedFilters.value = false;
  store
    .dispatch('applyConversationFilters', { filters: payload })
    .catch(() => useAlert(t('CHAT_LIST.FETCH_ERROR')))
    .finally(emitConversationLoaded);
}

// #3147: o `?filters=` vem do "Ver todas" do relatório. Aplica como filtro avançado (o mesmo do botão Filtrar, que a
// pessoa vê e pode limpar) e tira do endereço. Não mexe nos filtros do link do Números (#1883), que usam outros nomes.
function applyRouteFilters() {
  const { filters: serializedFilters, ...query } = route.query;
  if (!serializedFilters) return false;

  router.replace({ query });
  // Só na lista geral: numa caixa, etiqueta, time, pasta ou menção o filtro avançado trocaria o escopo da tela.
  const telaComEscopo =
    props.conversationInbox ||
    props.teamId ||
    props.label ||
    props.foldersId ||
    props.conversationType;
  if (telaComEscopo) return false;

  const filters = parseRouteFilters(serializedFilters);
  if (!filters) return false;

  store.dispatch('setConversationFilters', filters);
  onApplyFilter(filters);
  return true;
}

function closeAdvanceFiltersModal() {
  showAdvancedFilters.value = false;
  appliedFilter.value = [];
}

function onUpdateSavedFilter(payload, folderName) {
  const transformedPayload = useSnakeCase(payload);
  const payloadData = {
    ...unref(activeFolder),
    name: unref(folderName),
    query: filterQueryGenerator(transformedPayload),
  };
  store.dispatch('customViews/update', payloadData);
  closeAdvanceFiltersModal();
}

function onClickOpenAddFoldersModal() {
  showAddFoldersModal.value = true;
}

function onCloseAddFoldersModal() {
  showAddFoldersModal.value = false;
}

function onClickOpenDeleteFoldersModal() {
  showDeleteFoldersModal.value = true;
}

function onCloseDeleteFoldersModal() {
  showDeleteFoldersModal.value = false;
}

function setParamsForEditFolderModal() {
  // Here we are setting the params for edit folder modal to show the existing values.

  // For agent, team, inboxes,and campaigns we get only the id's from the query.
  // So we are mapping the id's to the actual values.

  // For labels we get the name of the label from the query.
  // If we delete the label from the label list then we will not be able to show the label name.

  // For custom attributes we get only attribute key.
  // So we are mapping it to find the input type of the attribute to show in the edit folder modal.
  return {
    agents: agentList.value,
    teams: teamsList.value,
    inboxes: inboxesList.value,
    labels: labels.value,
    campaigns: campaigns.value,
    contacts: [getContact.value(folderContactId.value)],
    languages: languages,
    countries: countries,
    priority: [
      { id: 'low', name: t('CONVERSATION.PRIORITY.OPTIONS.LOW') },
      { id: 'medium', name: t('CONVERSATION.PRIORITY.OPTIONS.MEDIUM') },
      { id: 'high', name: t('CONVERSATION.PRIORITY.OPTIONS.HIGH') },
      { id: 'urgent', name: t('CONVERSATION.PRIORITY.OPTIONS.URGENT') },
    ],
    filterTypes: advancedFilterTypes.value,
    allCustomAttributes: conversationCustomAttributes.value,
  };
}

function initializeExistingFilterToModal() {
  const statusFilter = initializeStatusAndAssigneeFilterToModal(
    activeStatus.value,
    currentUserDetails.value,
    abaDaLista.value
  );
  // TODO: Remove the usage of useCamelCase after migrating useFilter to camelcase
  if (statusFilter) {
    appliedFilter.value = [...appliedFilter.value, useCamelCase(statusFilter)];
  }

  // TODO: Remove the usage of useCamelCase after migrating useFilter to camelcase
  const otherFilters = initializeInboxTeamAndLabelFilterToModal(
    props.conversationInbox,
    inbox.value,
    props.teamId,
    activeTeam.value,
    props.label
  ).map(useCamelCase);

  appliedFilter.value = [...appliedFilter.value, ...otherFilters];
}

function initializeFolderToFilterModal(newActiveFolder) {
  // Here we are setting the params for edit folder modal.
  //  To show the existing values. when we click on edit folder button.

  // Here we get the query from the active folder.
  // And we are mapping the query to the actual values.
  // To show in the edit folder modal by the help of generateValuesForEditCustomViews helper.
  const query = unref(newActiveFolder)?.query?.payload;
  if (!Array.isArray(query)) return;

  const newFilters = query.map(filter => {
    const transformed = useCamelCase(filter);
    const values = Array.isArray(transformed.values)
      ? generateValuesForEditCustomViews(
          useSnakeCase(filter),
          setParamsForEditFolderModal()
        )
      : [];

    return {
      attributeKey: transformed.attributeKey,
      attributeModel: transformed.attributeModel,
      customAttributeType: transformed.customAttributeType,
      filterOperator: transformed.filterOperator,
      queryOperator: transformed.queryOperator ?? 'and',
      values,
    };
  });

  appliedFilter.value = [...appliedFilter.value, ...newFilters];
}

function initalizeAppliedFiltersToModal() {
  appliedFilter.value = [...appliedFilters.value];
}

function onToggleAdvanceFiltersModal() {
  if (showAdvancedFilters.value === true) {
    closeAdvanceFiltersModal();
    return;
  }

  if (!hasAppliedFilters.value && !hasActiveFolders.value) {
    initializeExistingFilterToModal();
  }
  if (hasActiveFolders.value) {
    initializeFolderToFilterModal(activeFolder.value);
  }
  if (hasAppliedFilters.value) {
    initalizeAppliedFiltersToModal();
  }

  showAdvancedFilters.value = true;
}

// #3901: o período (e, na #3943, se os grupos ficam de fora) que foi ao servidor na última leitura da lista.
let periodoPedido = null;
const chaveDoPeriodo = computed(() =>
  JSON.stringify([filtroDoPeriodo.value, semGrupos.value])
);

function fetchConversations() {
  periodoPedido = chaveDoPeriodo.value;
  store.dispatch('updateChatListFilters', conversationFilters.value);
  store.dispatch('fetchAllConversations').then(emitConversationLoaded);
}

function resetAndFetchData() {
  appliedFilter.value = [];
  resetBulkActions();
  store.dispatch('conversationPage/reset');
  store.dispatch('emptyAllConversations');
  store.dispatch('clearConversationFilters');
  if (hasActiveFolders.value) {
    const payload = activeFolder.value.query;
    fetchSavedFilteredConversations(payload);
  }
  if (props.foldersId) {
    return;
  }
  fetchConversations();
}

function loadMoreConversations() {
  if (hasCurrentPageEndReached.value || chatListLoading.value) {
    return;
  }

  if (!hasAppliedFiltersOrActiveFolders.value) {
    fetchConversations();
  } else if (hasActiveFolders.value) {
    const payload = activeFolder.value.query;
    fetchSavedFilteredConversations(payload);
  } else if (hasAppliedFilters.value) {
    fetchFilteredConversations(appliedFilters.value);
  }
}

function updateAssigneeTab(selectedTab) {
  if (activeAssigneeTab.value !== selectedTab) {
    resetBulkActions();
    emitter.emit('clearSearchInput');
    activeAssigneeTab.value = selectedTab;
    if (!currentPage.value) {
      fetchConversations();
    } else {
      store.dispatch('invalidateConversationListRequests');
      store.dispatch('updateChatListFilters', conversationFilters.value);
    }
  }
}

function mudarPeriodo(valor) {
  periodo.value = valor;
  // As datas escolhidas não ficam guardadas: na volta, a lista abre em "Qualquer dia" (um cliente que escreveu
  // depois da data final não some sem aviso na semana seguinte).
  updateUISettings({
    conversations_filter_by: {
      ...(uiSettings.value.conversations_filter_by || {}),
      ultima_mensagem: typeof valor === 'string' ? valor : PERIODO.QUALQUER,
    },
  });
  resetAndFetchData();
}
const limparPeriodo = () => mudarPeriodo(PERIODO.QUALQUER);
// O período mudou sem a pessoa tocar (virou o dia com "Hoje", 7 ou 30 dias; a conta e o fuso chegaram depois da
// primeira leitura; o fuso mudou): a lista e as contagens vêm de novo. Quando a pessoa escolhe, a leitura já saiu
// com o período novo e aqui nada acontece.
// Com filtro avançado, pasta ou histórico do contato por cima, a lista é de outro pedido: reler aqui apagaria o filtro
// que a pessoa acabou de aplicar.
watch(chaveDoPeriodo, chave => {
  if (hasAppliedFiltersOrActiveFolders.value || appliedContactFilter.value) {
    return;
  }
  if (periodoPedido !== null && chave !== periodoPedido) resetAndFetchData();
});

const escolherAsDatas = ref(null);
const abrirEscolherAsDatas = () => escolherAsDatas.value?.abrir(periodo.value);
const voltarAoFiltrar = () => cabecalhoNovo.value?.abrirFiltrar();

// Depois de um toque na lista vazia o foco vai para a aba ativa, e não se perde no fim da página para quem usa
// teclado ou leitor de tela.
const focarNaAbaAtiva = async () => {
  await nextTick();
  document.querySelector(`#lista-aba-${activeAssigneeTab.value}`)?.focus();
};

// Em "Quem espera", sem período, quando a maioria das 5 primeiras conversas (fora as fixadas) não tem mensagem há
// mais de 30 dias (a primeira sozinha engana: costuma ser a parada há meses em que o cliente escreveu ontem),
// a linha de ajuda do topo oferece "Ver só os últimos 30 dias": o caminho de um toque até o filtro, sem aviso e sem
// "Agora não" (o Rodrigo tirou o aviso amarelo em 14/12/2026). O toque liga o filtro e o chip ✕ é a volta.
const PARADA_DIAS = 30;
const paradaNoTopo = computed(() => {
  if (
    activeSortBy.value !== wootConstants.SORT_BY_TYPE.WAITING_SINCE_ASC ||
    periodo.value !== PERIODO.QUALQUER
  )
    return false;
  const topo = conversationList.value
    .filter(({ id }) => !fixadas.value.has(id))
    .slice(0, 5);
  // O relógio da lista (e não Date.now(), que o Vue não acompanha) faz o link aparecer quando a conversa cruza os 30 dias.
  const limite = relogioDaLista.value - PARADA_DIAS * 86400;
  const paradas = topo.filter(conversa => {
    const ultima = ultimaMensagemEm(conversa) ?? conversa.timestamp;
    return Boolean(ultima) && ultima < limite;
  });
  return paradas.length > topo.length / 2;
});
// O link some depois do toque: o foco vai para a aba ativa, não para o ✕ do chip (um Enter a mais desfaria o pedido).
const verUltimos30Dias = () => {
  mudarPeriodo(PERIODO.TRINTA);
  focarNaAbaAtiva();
};

// A lista vazia com o período ligado: título da aba (ou do status) com o período, e o caminho para a aba que tem
// conversa no período. Sem conversa em aba nenhuma, "Ninguém escreveu hoje.".
const VAZIA_DO_PERIODO_POR_ABA = {
  me: 'VAZIA_MINHAS',
  unassigned: 'VAZIA_PARA_PEGAR',
  all: 'VAZIA_TODAS',
};
const mostraListaVaziaDoPeriodo = computed(
  () =>
    mostraChipDoPeriodo.value &&
    !chatListLoading.value &&
    !conversationList.value.length
);
// A lista não carregou: a tela não pode dizer "ninguém escreveu". Só a contagem falhar não basta (ela tem pedido
// próprio): aí as abas mostram "—" e a lista vazia continua a de sempre.
const listaFalhou = computed(
  () =>
    usaCabecalhoNovo.value &&
    !chatListLoading.value &&
    !conversationList.value.length &&
    conversationStats.value.listaFalhou
);
const irParaAbaDaListaVazia = aba => {
  updateAssigneeTab(aba);
  focarNaAbaAtiva();
};
// #3943: o botão "Mostrar grupos" / "Esconder grupos".
const alternarGrupos = () => {
  mostrarGrupos.value = !mostrarGrupos.value;
  updateUISettings({
    conversations_filter_by: {
      ...(uiSettings.value.conversations_filter_by || {}),
      mostrar_grupos: mostrarGrupos.value,
    },
  });
  resetAndFetchData();
};
const mostrarGruposDaListaVazia = () => {
  alternarGrupos();
  focarNaAbaAtiva();
};
const verQualquerDia = () => {
  limparPeriodo();
  focarNaAbaAtiva();
};
const destinoDaListaVazia = computed(() => {
  // Só com as contagens do período na tela: um número velho levaria a outra aba vazia.
  if (!conversationStats.value.atual) return null;
  const outra = assigneeTabItems.value.find(
    item => item.key !== abaDaLista.value && item.count > 0
  );
  if (!outra) return null;
  return {
    aba: outra.key,
    nome: outra.name,
    n: outra.count,
    periodo: rotuloDoPeriodo(periodo.value, t, 'DE'),
  };
});
const tituloDaListaVaziaDoPeriodo = computed(() => {
  const nome = rotuloDoPeriodo(periodo.value, t, 'FRASE');
  // O status vem antes: em Resolvidas, "Ninguém escreveu" esconderia as abertas de hoje.
  if (VAZIA_POR_STATUS[activeStatus.value]) {
    return t('LISTA_DE_CONVERSAS.PERIODO.VAZIA_STATUS', {
      status: t(
        `LISTA_DE_CONVERSAS.PERIODO.STATUS_${VAZIA_POR_STATUS[activeStatus.value]}`
      ),
      periodo: nome,
    });
  }
  const { atual, allCount, grupos } = conversationStats.value;
  if (atual && allCount === 0) {
    // #3943: com grupo escondido em qualquer aba, alguém escreveu: só não foi um cliente.
    return semGrupos.value && grupos?.all > 0
      ? t('LISTA_DE_CONVERSAS.GRUPOS.VAZIA_NENHUM_CLIENTE', { periodo: nome })
      : t('LISTA_DE_CONVERSAS.PERIODO.VAZIA_NINGUEM', { periodo: nome });
  }
  const chave = VAZIA_DO_PERIODO_POR_ABA[abaDaLista.value] || 'VAZIA_TODAS';
  return t(`LISTA_DE_CONVERSAS.PERIODO.${chave}`, { periodo: nome });
});

function onBasicFilterChange(value, type) {
  if (type === 'status') {
    activeStatus.value = value;
  } else {
    activeSortBy.value = value;
  }

  if (type === 'sort' && hasAppliedFiltersOrActiveFolders.value) {
    resetBulkActions();
    store.dispatch('conversationPage/reset');
    store.dispatch('emptyAllConversations');

    if (hasActiveFolders.value) {
      fetchSavedFilteredConversations(activeFolder.value.query);
    } else {
      fetchFilteredConversations(appliedFilters.value);
    }
    return;
  }

  resetAndFetchData();
}

function openLastSavedItemInFolder() {
  const lastItemOfFolder = folders.value[folders.value.length - 1];
  const lastItemId = lastItemOfFolder.id;
  router.push({
    name: 'folder_conversations',
    params: { id: lastItemId },
  });
}

function openLastItemAfterDeleteInFolder() {
  if (folders.value.length > 0) {
    openLastSavedItemInFolder();
  } else {
    router.push({ name: 'home' });
    fetchConversations();
  }
}

function redirectToConversationList() {
  // #1883: com o filtro do link ligado, a lista volta filtrada.
  irParaALista(buildConversationListPath(), temFiltroDoLink.value);
}

async function assignPriority(priority, conversationId = null) {
  store.dispatch('setCurrentChatPriority', {
    priority,
    conversationId,
  });
  store.dispatch('assignPriority', { conversationId, priority }).then(() => {
    useTrack(CONVERSATION_EVENTS.CHANGE_PRIORITY, {
      newValue: priority,
      from: 'Context menu',
    });
    useAlert(
      t('CONVERSATION.PRIORITY.CHANGE_PRIORITY.SUCCESSFUL', {
        priority,
        conversationId,
      })
    );
  });
}

async function markAsUnread(conversationId) {
  try {
    await store.dispatch('markMessagesUnread', {
      id: conversationId,
    });
    redirectToConversationList();
  } catch (error) {
    // Ignore error
  }
}
async function markAsRead(conversationId) {
  try {
    await store.dispatch('markMessagesRead', {
      id: conversationId,
    });
  } catch (error) {
    // Ignore error
  }
}

async function onAssignTeam(team, conversationId = null) {
  try {
    await store.dispatch('assignTeam', {
      conversationId,
      teamId: team.id,
    });
    useAlert(
      t('CONVERSATION.CARD_CONTEXT_MENU.API.TEAM_ASSIGNMENT.SUCCESFUL', {
        team: team.name,
        conversationId,
      })
    );
  } catch (error) {
    useAlert(t('CONVERSATION.CARD_CONTEXT_MENU.API.TEAM_ASSIGNMENT.FAILED'));
  }
}

function toggleConversationStatus(
  conversationId,
  status,
  snoozedUntil,
  customAttributes = null
) {
  const payload = {
    conversationId,
    status,
    snoozedUntil,
  };

  if (customAttributes) {
    payload.customAttributes = customAttributes;
  }

  store.dispatch('toggleStatus', payload).then(() => {
    useAlert(t('CONVERSATION.CHANGE_STATUS'));
  });
}

function handleResolveConversation(conversationId, status, snoozedUntil) {
  if (status !== wootConstants.STATUS_TYPE.RESOLVED) {
    toggleConversationStatus(conversationId, status, snoozedUntil);
    return;
  }

  // Check for required attributes before resolving
  const conversation = getConversationById.value(conversationId);
  const currentCustomAttributes = conversation?.custom_attributes || {};
  const { hasMissing, missing } = checkMissingAttributes(
    currentCustomAttributes
  );

  if (hasMissing) {
    // Pass conversation context through the modal's API
    const conversationContext = {
      id: conversationId,
      snoozedUntil,
    };
    resolveAttributesModalRef.value?.open(
      missing,
      currentCustomAttributes,
      conversationContext
    );
  } else {
    toggleConversationStatus(conversationId, status, snoozedUntil);
  }
}

function handleResolveWithAttributes({ attributes, context }) {
  if (context) {
    const existingConversation = getConversationById.value(context.id);
    const currentCustomAttributes =
      existingConversation?.custom_attributes || {};
    const mergedAttributes = { ...currentCustomAttributes, ...attributes };

    toggleConversationStatus(
      context.id,
      wootConstants.STATUS_TYPE.RESOLVED,
      context.snoozedUntil,
      mergedAttributes
    );
  }
}

function allSelectedConversationsStatus(status) {
  if (!selectedConversations.value.length) return false;
  return selectedConversations.value.every(item => {
    return getConversationById.value(item)?.status === status;
  });
}

function toggleSelectAll(check) {
  selectAllConversations(check, conversationList);
}

// #1801: a tela inicial pede uma aba. Aba que a pessoa não tem é ignorada; com filtro avançado
// aplicado, o filtro sai junto (senão a lista seguiria filtrada e o clique pareceria não fazer nada).
function abrirAbaDaTelaInicial(aba) {
  if (!assigneeTabItems.value.some(item => item.key === aba)) return;
  if (!hasAppliedFilters.value) {
    updateAssigneeTab(aba);
    return;
  }
  activeAssigneeTab.value = aba;
  resetAndFetchData();
}
useEmitter(BUS_EVENTS.TELA_INICIAL_ABA, abrirAbaDaTelaInicial);
// #1883: a releitura voltou a lista longa (mais de 5 páginas) para a primeira página.
const conversationListComponentRef = ref(null);
// #2211: a busca no topo da lista. Enquanto busca, a lista some (sem desmontar) e o resultado aparece no
// lugar; o ✕ volta a lista como estava: aba, filtro e a posição da rolagem.
const busca = useBuscaDaLista();
const buscaAtiva = computed(() => usaCabecalhoNovo.value && busca.ativa.value);
const { nenhumaConversa, comoChega } = usePrimeiraConversaDoGuia({
  listaVazia,
  abas: assigneeTabItems,
  contagemAtual: computed(() => conversationStats.value.atual),
  semAbas: computed(
    () =>
      hasAppliedFiltersOrActiveFolders.value ||
      listaJuntaDoLink.value ||
      buscaAtiva.value
  ),
  abaAtiva: activeAssigneeTab,
  status: activeStatus,
  caixas: inboxesList,
  abrirAba: updateAssigneeTab,
  verAbertas: () => {
    store.dispatch('setChatStatusFilter', wootConstants.STATUS_TYPE.OPEN);
    onBasicFilterChange(wootConstants.STATUS_TYPE.OPEN, 'status');
  },
});
// #3408: o painel de busca da conversa pediu "Buscar em todas as conversas" com o texto dele. Sem o campo no topo da
// lista (lista antiga, filtro ou pasta ligados), a mesma palavra vai para a busca geral: nunca um toque sem resposta.
watch(
  pedidoDeBusca,
  texto => {
    if (texto === null) return;
    pedidoDeBusca.value = null;
    if (usaCabecalhoNovo.value) {
      busca.texto.value = texto;
      return;
    }
    router.push({
      name: 'search',
      params: { accountId: currentAccountId.value },
      query: { q: texto },
    });
  },
  { immediate: true }
);
let rolagemAntesDaBusca = 0;
watch(buscaAtiva, async (ativa, antes) => {
  const lista = conversationListComponentRef.value?.conversationListRef;
  if (ativa && !antes) {
    rolagemAntesDaBusca = lista?.scrollTop || 0;
    return;
  }
  if (!ativa && antes) {
    await nextTick();
    if (lista) lista.scrollTop = rolagemAntesDaBusca;
  }
});
useEmitter(BUS_EVENTS.LISTA_DO_FILTRO_DO_LINK_NO_TOPO, () => {
  const lista = conversationListComponentRef.value?.conversationListRef;
  if (lista) lista.scrollTop = 0;
});
useConversationStatsRefetch({
  filters: conversationFilters,
  isDisabled: hasAppliedFiltersOrActiveFolders,
});
useEmitter(CMD_SWITCH_TAB, updateAssigneeTab);
useEmitter(CMD_MARK_UNREAD, markAsUnread);

function initializeConversationList() {
  activeAssigneeTab.value = abaAoAbrir();
  store.dispatch('setChatListFilters', conversationFilters.value);
  setFiltersFromUISettings();
  activeStatus.value = statusDoFiltroDoLink(
    filtroDoLink.value,
    activeStatus.value,
    wootConstants.STATUS_TYPE.OPEN,
    wootConstants.STATUS_TYPE.ALL
  );
  store.dispatch('setChatStatusFilter', activeStatus.value);
  store.dispatch('setChatSortFilter', activeSortBy.value);
  if (!applyRouteFilters()) resetAndFetchData();
  if (hasActiveFolders.value) {
    store.dispatch('campaigns/get');
  }
}

onMounted(() => {
  const savedSort = uiSettings.value.conversations_filter_by?.order_by;
  // Restore account-gated sorts after the in-flight account request settles.
  if (isLastMessageSort(savedSort) && accountUIFlags.value.isFetchingItem) {
    watch(
      () => accountUIFlags.value.isFetchingItem,
      initializeConversationList,
      { once: true }
    );
    return;
  }
  initializeConversationList();
});

const deleteConversationDialogRef = ref(null);
const selectedConversationId = ref(null);

async function deleteConversation() {
  try {
    await store.dispatch('deleteConversation', selectedConversationId.value);
    redirectToConversationList();
    selectedConversationId.value = null;
    deleteConversationDialogRef.value.close();
    useAlert(t('CONVERSATION.SUCCESS_DELETE_CONVERSATION'));
  } catch (error) {
    useAlert(t('CONVERSATION.FAIL_DELETE_CONVERSATION'));
  }
}

const handleDelete = conversationId => {
  selectedConversationId.value = conversationId;
  deleteConversationDialogRef.value.open();
};

provide('selectConversation', selectConversation);
provide('deSelectConversation', deSelectConversation);
provide('assignAgent', onAssignAgent);
provide('assignTeam', onAssignTeam);
provide('assignLabels', onAssignLabels);
provide('removeLabels', onRemoveLabels);
provide('updateConversationStatus', handleResolveConversation);
provide('markAsUnread', markAsUnread);
provide('markAsRead', markAsRead);
provide('assignPriority', assignPriority);
provide('isConversationSelected', isConversationSelected);
provide('deleteConversation', handleDelete);

watch(activeTeam, () => resetAndFetchData());
watch(crmPipelineId, value => {
  writeFunnelChoice(currentAccountId.value, currentUser.value?.id, value);
  resetAndFetchData();
});

watch(
  computed(() => props.conversationInbox),
  () => resetAndFetchData()
);
watch(
  computed(() => props.label),
  () => resetAndFetchData()
);
watch([pastaDoEmail, versaoDasPastas], () => resetAndFetchData());
// Os valores do link, não o filtro já combinado: aplicar um filtro avançado não pode disparar uma releitura que o apaga.
// O filtro do link abre num status próprio (Abertas no Números, todos em Seus posts) sem gravar a escolha da pessoa:
// quando o link sai (Limpar, menu), a lista volta ao status salvo.
watch(assinaturaDoLink, () => {
  if (!temFiltroDoLink.value) {
    setFiltersFromUISettings();
    store.dispatch('setChatStatusFilter', activeStatus.value);
  }
  resetAndFetchData();
});

// A seta "Limpar filtros" do topo: um clique limpa tudo. Com o link no endereço (mesmo com o filtro avançado por cima),
// tira o link e o watch acima relê a lista, o que também tira o avançado.
function onResetFilters() {
  limparTudoDoLink(resetAndFetchData);
}

// "Esperando há mais de N min": a conversa que cruza o limite entra numa releitura por minuto.
useReleituraPeriodica(
  computed(() => Boolean(filtroDoLink.value.esperandoMin)),
  () => store.dispatch('releerFiltroDoLink')
);
watch(
  computed(() => props.conversationType),
  (type, previousType) => {
    // Só entrar ou sair de "Em que participo" troca a aba; nas outras listas a escolha da pessoa fica.
    const { PARTICIPATING } = wootConstants.CONVERSATION_TYPE;
    if ([type, previousType].includes(PARTICIPATING)) {
      activeAssigneeTab.value = defaultAssigneeTab();
    }
    resetAndFetchData();
  }
);

watch(activeFolder, (newVal, oldVal) => {
  if (newVal !== oldVal) {
    store.dispatch('customViews/setActiveConversationFolder', newVal || null);
  }
  resetAndFetchData();
});

watch(chatLists, () => {
  chatsOnView.value = conversationList.value;
});

// Filters can be applied from outside the list, so clear the selection here.
watch(appliedFilters, () => resetBulkActions());
</script>

<template>
  <div
    class="flex flex-col flex-shrink-0 conversations-list-wrap bg-n-surface-1 relative"
    :class="[
      { hidden: !showConversationList, 'min-w-0': usaCabecalhoNovo },
      isOnExpandedLayout ? 'basis-full' : 'w-[340px] 2xl:w-[412px]',
    ]"
  >
    <slot />
    <ListaCabecalho
      v-if="usaCabecalhoNovo"
      ref="cabecalhoNovo"
      :page-title="pageTitle"
      :active-status="activeStatus"
      :active-sort-by="activeSortBy"
      :is-on-expanded-layout="isOnExpandedLayout"
      :periodo="periodo"
      :tem-parada-no-topo="paradaNoTopo && !buscaAtiva"
      @basic-filter-change="onBasicFilterChange"
      @filters-modal="onToggleAdvanceFiltersModal"
      @periodo="mudarPeriodo"
      @escolher-datas="abrirEscolherAsDatas"
      @ver-ultimos30-dias="verUltimos30Dias"
    />
    <ChatListHeader
      v-else
      :page-title="pageTitle"
      :contact-filter="appliedContactFilter"
      :has-applied-filters="hasAppliedFilters"
      :has-active-folders="hasActiveFolders"
      :has-link-filter="temFiltroDoLink"
      :active-status="activeStatus"
      :is-on-expanded-layout="isOnExpandedLayout"
      :conversation-stats="conversationStats"
      :is-list-loading="chatListLoading && !conversationList.length"
      @add-folders="onClickOpenAddFoldersModal"
      @delete-folders="onClickOpenDeleteFoldersModal"
      @filters-modal="onToggleAdvanceFiltersModal"
      @reset-filters="onResetFilters"
      @basic-filter-change="onBasicFilterChange"
    />
    <EscolherAsDatas
      v-if="usaCabecalhoNovo"
      ref="escolherAsDatas"
      :fuso="fusoDosFiltros"
      @aplicar="mudarPeriodo"
      @voltar="voltarAoFiltrar"
    />
    <CampoDaBusca v-if="usaCabecalhoNovo" v-model="busca.texto.value" />

    <!-- #1941: lista de uma caixa WAHA comum cujo WhatsApp parou. -->
    <FaixaDoWhatsapp :caixa="inbox" />

    <TeleportWithDirection
      v-if="showAddFoldersModal"
      to="#saveFilterTeleportTarget"
    >
      <SaveCustomView
        v-model="appliedFilter"
        :custom-views-query="foldersQuery"
        :open-last-saved-item="openLastSavedItemInFolder"
        @close="onCloseAddFoldersModal"
      />
    </TeleportWithDirection>

    <DeleteCustomViews
      v-if="showDeleteFoldersModal"
      v-model:show="showDeleteFoldersModal"
      :active-custom-view="activeFolder"
      :custom-views-id="foldersId"
      :open-last-item-after-delete="openLastItemAfterDeleteInFolder"
      @close="onCloseDeleteFoldersModal"
    />

    <FunnelFilter
      v-if="
        isCrmEnabled && !hasAppliedFiltersOrActiveFolders && !temFiltroDoLink
      "
      v-show="!buscaAtiva"
      v-model="crmPipelineId"
      :lista-nova="listaNova"
    >
      <template v-if="mostraLinhaDeChips" #antes>
        <BotaoDeGrupos
          v-if="mostraBotaoDeGrupos"
          :mostrando="mostrarGrupos"
          @alternar="alternarGrupos"
        />
        <ChipDoStatus
          v-if="mostraChipDoStatus"
          :status="activeStatus"
          @limpar="voltarParaAbertas"
        />
        <ChipDoPeriodo
          v-if="mostraChipDoPeriodo"
          :periodo="periodo"
          @limpar="limparPeriodo"
        />
      </template>
    </FunnelFilter>
    <div
      v-else-if="mostraLinhaDeChips"
      v-show="!buscaAtiva"
      class="flex flex-wrap gap-2 px-4 pb-2"
    >
      <BotaoDeGrupos
        v-if="mostraBotaoDeGrupos"
        :mostrando="mostrarGrupos"
        @alternar="alternarGrupos"
      />
      <ChipDoStatus
        v-if="mostraChipDoStatus"
        :status="activeStatus"
        @limpar="voltarParaAbertas"
      />
      <ChipDoPeriodo
        v-if="mostraChipDoPeriodo"
        :periodo="periodo"
        @limpar="limparPeriodo"
      />
    </div>

    <template v-if="!hasAppliedFiltersOrActiveFolders && !listaJuntaDoLink">
      <ListaAbas
        v-if="listaNova"
        v-show="!buscaAtiva"
        :painel-id="PAINEL_DA_LISTA"
        :items="assigneeTabItems"
        :active-tab="activeAssigneeTab"
        @chat-tab-change="updateAssigneeTab"
      />
      <ChatTypeTabs
        v-else
        :items="assigneeTabItems"
        :active-tab="activeAssigneeTab"
        is-compact
        @chat-tab-change="updateAssigneeTab"
      />
    </template>

    <ResultadoDaBusca
      v-if="buscaAtiva"
      :resultado="busca.resultado.value"
      :buscado="busca.buscado.value"
      :texto="busca.texto.value"
      :carregando="busca.carregando.value"
      :erro="busca.erro.value"
      @tentar="busca.buscar"
    />
    <ListaVaziaDoPeriodo
      v-if="listaFalhou && !buscaAtiva"
      falhou
      :titulo="t('LISTA_DE_CONVERSAS.PERIODO.NAO_CARREGOU')"
      @tentar="resetAndFetchData"
    />
    <ListaVaziaDoPeriodo
      v-else-if="mostraListaVaziaDoPeriodo && !buscaAtiva"
      :titulo="tituloDaListaVaziaDoPeriodo"
      :destino="destinoDaListaVazia"
      :grupos-escondidos="gruposEscondidosNaAba"
      @mostrar-grupos="mostrarGruposDaListaVazia"
      @ir-para="irParaAbaDaListaVazia"
      @qualquer-dia="verQualquerDia"
    />
    <div v-else-if="!buscaAtiva && listaVazia" class="flex flex-col">
      <p
        class="flex overflow-auto justify-center items-center p-4"
        :class="[
          usaCabecalhoNovo && 'text-center text-sm text-n-slate-11',
          gruposEscondidosNaAba && '!pb-0 !mb-0',
        ]"
        :data-lista-vazia="usaCabecalhoNovo || undefined"
        :data-guia="nenhumaConversa ? 'conversations-list' : undefined"
        data-guia-espera
      >
        {{ comoChega || textoDaListaVazia }}
      </p>
      <!-- #3943: a aba ficou vazia porque os grupos saíram: o caminho até eles, aqui mesmo. -->
      <button
        v-if="gruposEscondidosNaAba"
        type="button"
        data-ver-grupos
        class="self-center px-4 text-sm font-medium underline bg-transparent border-0 rounded-lg min-h-11 text-n-blue-11 underline-offset-4"
        @click="mostrarGruposDaListaVazia"
      >
        {{
          t(
            'LISTA_DE_CONVERSAS.GRUPOS.VER',
            { n: gruposEscondidosNaAba },
            gruposEscondidosNaAba
          )
        }}
      </button>
    </div>
    <ConversationBulkActions
      v-show="!buscaAtiva"
      :conversations="selectedConversations"
      :all-conversations-selected="allConversationsSelected"
      :selected-inboxes="uniqueInboxes"
      :show-open-action="allSelectedConversationsStatus('open')"
      :show-resolved-action="allSelectedConversationsStatus('resolved')"
      :show-snoozed-action="allSelectedConversationsStatus('snoozed')"
      :class="isOnExpandedLayout && 'sm:!w-[24rem] !w-full'"
      @select-all-conversations="toggleSelectAll"
    />
    <ConversationList
      v-show="!buscaAtiva"
      :id="listaNova ? PAINEL_DA_LISTA : undefined"
      ref="conversationListComponentRef"
      guia="conversations-list"
      :role="listaComAbas ? 'tabpanel' : undefined"
      :aria-labelledby="listaComAbas ? `lista-aba-${abaDaLista}` : undefined"
      :conversation-list="conversationList"
      :is-loading="chatListLoading"
      :com-esqueleto="listaNova"
      :show-end-of-list-message="showEndOfListMessage"
      :label="label"
      :team-id="teamId"
      :folders-id="foldersId"
      :conversation-type="conversationType"
      :show-assignee="showAssigneeInConversationCard"
      :is-on-expanded-layout="isOnExpandedLayout"
      @load-more="loadMoreConversations"
    />
    <Dialog
      ref="deleteConversationDialogRef"
      type="alert"
      :title="
        $t('CONVERSATION.DELETE_CONVERSATION.TITLE', {
          conversationId: selectedConversationId,
        })
      "
      :description="$t('CONVERSATION.DELETE_CONVERSATION.DESCRIPTION')"
      :confirm-button-label="$t('CONVERSATION.DELETE_CONVERSATION.CONFIRM')"
      @confirm="deleteConversation"
      @close="selectedConversationId = null"
    />
    <TeleportWithDirection
      v-if="showAdvancedFilters"
      to="#conversationFilterTeleportTarget"
    >
      <ConversationFilter
        v-model="appliedFilter"
        :folder-name="activeFolderName"
        :is-folder-view="hasActiveFolders"
        @apply-filter="onApplyFilter"
        @update-folder="onUpdateSavedFilter"
        @close="closeAdvanceFiltersModal"
      />
    </TeleportWithDirection>
    <ConversationResolveAttributesModal
      ref="resolveAttributesModalRef"
      @submit="handleResolveWithAttributes"
    />
  </div>
</template>
