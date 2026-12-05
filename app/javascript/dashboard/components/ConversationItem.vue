<script setup>
import { computed, inject, nextTick, onBeforeUnmount, ref, watch } from 'vue';
import { useRouter } from 'vue-router';
import { useStore, useMapGetter } from 'dashboard/composables/store';
import { frontendURL, conversationUrl } from 'dashboard/helper/URLHelper';
import ConversationCard from './widgets/conversation/ConversationCard.vue';
import ConversationCardExpanded from 'dashboard/components-next/Conversation/ConversationCard/ConversationCardExpanded.vue';
import ContextMenu from 'dashboard/components/ui/ContextMenu.vue';
import ConversationContextMenu from './widgets/conversation/contextMenu/Index.vue';
import CardDaConversa from 'dashboard/components-next/Conversation/ListaDeConversas/CardDaConversa.vue';
import { CHAVE_DAS_FIXADAS } from 'dashboard/components-next/Conversation/ListaDeConversas/fixar/useFixadasNaLista';
import { useListaNova } from 'dashboard/components-next/Conversation/ListaDeConversas/useListaNova';
import { useCanOperateConversation } from 'dashboard/composables/useCanOperateConversation';
import { useFiltrosDoLinkNaCaixa } from 'dashboard/composables/chatlist/useFiltrosDoLinkNaCaixa';

const props = defineProps({
  source: { type: Object, required: true },
  teamId: { type: [String, Number], default: 0 },
  label: { type: String, default: '' },
  conversationType: { type: String, default: '' },
  foldersId: { type: [String, Number], default: 0 },
  showAssignee: { type: Boolean, default: false },
  showExpanded: { type: Boolean, default: false },
});

const router = useRouter();
const store = useStore();
// #1883: a conversa aberta em outra aba (Ctrl/Cmd+clique) leva o filtro do link, como o clique normal.
const { enderecoComLink } = useFiltrosDoLinkNaCaixa();

const selectConversation = inject('selectConversation');
const deSelectConversation = inject('deSelectConversation');
const assignAgent = inject('assignAgent');
const assignTeam = inject('assignTeam');
const assignLabels = inject('assignLabels');
const removeLabels = inject('removeLabels');
const updateConversationStatus = inject('updateConversationStatus');
// Só a lista trava a rolagem com o menu aberto; no resultado da busca não há o que travar.
const toggleContextMenu = inject('toggleContextMenu', () => {});
const markAsUnread = inject('markAsUnread');
const markAsRead = inject('markAsRead');
const assignPriority = inject('assignPriority');
const isConversationSelected = inject('isConversationSelected');
const deleteConversation = inject('deleteConversation');
// #3363: fixar no topo da lista da própria pessoa. Vale também para quem só lê a conversa.
const fixadasNaLista = inject(CHAVE_DAS_FIXADAS, null);

const fixada = computed(() =>
  Boolean(fixadasNaLista?.fixadas.value.has(props.source.id))
);

// --- Context menu state (shared by both layouts) ---
const cardRef = ref(null);
const showContextMenu = ref(false);
const contextMenu = ref({ x: null, y: null });

// Reset context menu state when the row is recycled to a different conversation.
watch(
  () => props.source.id,
  () => {
    if (showContextMenu.value) {
      toggleContextMenu(false);
    }
    showContextMenu.value = false;
    contextMenu.value = { x: null, y: null };
  }
);

// A conversa saiu da lista, ou da parte visível, com o menu aberto: a lista volta a rolar.
onBeforeUnmount(() => {
  if (showContextMenu.value) toggleContextMenu(false);
});

const currentChat = useMapGetter('getSelectedChat');
// #2202: com a chave lista_quem_espera, o item novo da lista (mesmas props e eventos), sempre
// condensado: o layout expandido salvo não vale enquanto a chave estiver ligada.
const listaNova = useListaNova();
// Quem só lê a conversa (#1800): sem seleção em massa e, no menu, só abrir em nova aba e copiar o link.
const canOperate = useCanOperateConversation(computed(() => props.source));
const READ_ONLY_MENU = ['open-new-tab', 'copy-link'];
const inboxesList = useMapGetter('inboxes/getInboxes');
const activeInbox = useMapGetter('getSelectedInbox');
const accountId = useMapGetter('getCurrentAccountId');

const chatMetadata = computed(() => props.source.meta || {});
const assignee = computed(() => chatMetadata.value.assignee || {});
const senderId = computed(() => chatMetadata.value.sender?.id);

const currentContact = computed(() =>
  senderId.value ? store.getters['contacts/getContact'](senderId.value) : {}
);

const isActiveChat = computed(() => currentChat.value.id === props.source.id);

const inbox = computed(() => {
  const inboxId = props.source.inbox_id;
  return inboxId ? store.getters['inboxes/getInbox'](inboxId) : {};
});

const showInboxName = computed(
  () => !activeInbox.value && inboxesList.value.length > 1
);
const isInboxView = computed(() => !!activeInbox.value);
const showAssigneeForExpandedCard = computed(
  () => props.showExpanded || props.showAssignee
);

const conversationPath = computed(() =>
  frontendURL(
    conversationUrl({
      accountId: accountId.value,
      activeInbox: activeInbox.value,
      id: props.source.id,
      label: props.label,
      teamId: props.teamId,
      conversationType: props.conversationType,
      foldersId: props.foldersId,
    })
  )
);

const onCardClick = e => {
  const path = conversationPath.value;
  if (!path) return;

  if (e.metaKey || e.ctrlKey) {
    e.preventDefault();
    window.open(
      `${window.chatwootConfig.hostURL}${enderecoComLink(path)}`,
      '_blank',
      'noopener,noreferrer'
    );
    return;
  }

  if (isActiveChat.value) return;
  router.push({ path });
};

const onExpandedSelect = checked => {
  if (checked) {
    selectConversation(props.source.id, inbox.value.id);
  } else {
    deSelectConversation(props.source.id, inbox.value.id);
  }
};

// O foco volta aos pontinhos, se quem fechou o menu não o levou para outro lugar.
const voltarAosPontinhos = () => {
  if (document.activeElement === document.body) cardRef.value?.focarOpcoes();
};

const abrirMenuEm = (x, y) => {
  toggleContextMenu(true);
  contextMenu.value = { x, y };
  showContextMenu.value = true;
};

const openContextMenu = e => {
  e.preventDefault();
  abrirMenuEm(e.pageX || e.clientX, e.pageY || e.clientY);
};

const closeContextMenu = () => {
  toggleContextMenu(false);
  showContextMenu.value = false;
  contextMenu.value.x = null;
  contextMenu.value.y = null;
  setTimeout(voltarAosPontinhos);
};

// Com o menu aberto, os pontinhos fecham.
const onOpcoes = (x, y) =>
  showContextMenu.value ? closeContextMenu() : abrirMenuEm(x, y);

const onTrocarFixacao = async () => {
  closeContextMenu();
  await fixadasNaLista.trocar(props.source.id);
  // A conversa mudou de lugar na lista, e o navegador tira o foco de quem muda de lugar.
  await nextTick();
  voltarAosPontinhos();
};

const onUpdateConversation = (status, snoozedUntil) => {
  closeContextMenu();
  updateConversationStatus(props.source.id, status, snoozedUntil);
};

const onAssignAgent = agent => {
  assignAgent(agent, [props.source.id]);
  closeContextMenu();
};

const onAssignLabel = label => {
  assignLabels([label.title], [props.source.id]);
};

const onRemoveLabel = label => {
  removeLabels([label.title], [props.source.id]);
};

const onAssignTeam = team => {
  assignTeam(team, props.source.id);
  closeContextMenu();
};

const onMarkAsUnread = () => {
  markAsUnread(props.source.id);
  closeContextMenu();
};

const onMarkAsRead = () => {
  markAsRead(props.source.id);
  closeContextMenu();
};

const onAssignPriority = priority => {
  assignPriority(priority, props.source.id);
  closeContextMenu();
};

const onDeleteConversation = () => {
  deleteConversation(props.source.id);
  closeContextMenu();
};
</script>

<template>
  <!-- Expanded layout: wide screen + expanded setting -->
  <ConversationCardExpanded
    v-if="showExpanded && !listaNova"
    :chat="source"
    :current-contact="currentContact"
    :assignee="assignee"
    :inbox="inbox"
    :selected="isConversationSelected(source.id)"
    :is-active-chat="isActiveChat"
    :show-assignee="showAssigneeForExpandedCard"
    :show-inbox-name="showInboxName"
    :is-inbox-view="isInboxView"
    :selectable="canOperate"
    @select-conversation="onExpandedSelect"
    @de-select-conversation="onExpandedSelect"
    @click="onCardClick"
    @contextmenu="openContextMenu"
  />

  <!-- #2202: item "Quem está esperando" (chave lista_quem_espera) -->
  <CardDaConversa
    v-else-if="listaNova"
    ref="cardRef"
    :chat="source"
    :current-contact="currentContact"
    :assignee="assignee"
    :inbox="inbox"
    :selected="isConversationSelected(source.id)"
    :is-active-chat="isActiveChat"
    :show-assignee="showAssignee"
    :show-inbox-name="showInboxName"
    :selectable="canOperate"
    :fixada="fixada"
    :menu-aberto="showContextMenu"
    @click="onCardClick"
    @contextmenu="openContextMenu"
    @opcoes="onOpcoes"
    @select-conversation="selectConversation"
    @de-select-conversation="deSelectConversation"
  />

  <!-- Default (condensed) layout -->
  <ConversationCard
    v-else
    :chat="source"
    :current-contact="currentContact"
    :assignee="assignee"
    :inbox="inbox"
    :selected="isConversationSelected(source.id)"
    :is-active-chat="isActiveChat"
    :show-assignee="showAssignee"
    :show-inbox-name="showInboxName"
    :selectable="canOperate"
    @click="onCardClick"
    @contextmenu="openContextMenu"
    @select-conversation="selectConversation"
    @de-select-conversation="deSelectConversation"
  />

  <!-- Shared context menu for both layouts -->
  <ContextMenu
    v-if="showContextMenu"
    :x="contextMenu.x"
    :y="contextMenu.y"
    tela-de-toque
    @close="closeContextMenu"
  >
    <ConversationContextMenu
      :status="source.status"
      :inbox-id="inbox.id"
      :priority="source.priority"
      :chat-id="source.id"
      :has-unread-messages="source.unread_count > 0"
      :conversation-labels="source.labels"
      :conversation-url="conversationPath"
      :allowed-options="canOperate ? [] : READ_ONLY_MENU"
      :pode-fixar="listaNova && Boolean(fixadasNaLista)"
      :fixada="fixada"
      @trocar-fixacao="onTrocarFixacao"
      @update-conversation="onUpdateConversation"
      @assign-agent="onAssignAgent"
      @assign-label="onAssignLabel"
      @remove-label="onRemoveLabel"
      @assign-team="onAssignTeam"
      @mark-as-unread="onMarkAsUnread"
      @mark-as-read="onMarkAsRead"
      @assign-priority="onAssignPriority"
      @delete-conversation="onDeleteConversation"
      @close="closeContextMenu"
    />
  </ContextMenu>
</template>
