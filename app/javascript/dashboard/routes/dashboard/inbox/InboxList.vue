<script setup>
import { computed, ref, watch, onMounted, nextTick } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useStore, useMapGetter } from 'dashboard/composables/store';
import { useAlert, useTrack } from 'dashboard/composables';
import { useUISettings } from 'dashboard/composables/useUISettings';
import { useContaMudou } from 'dashboard/components/autonomia/guide/contaMudou';
import { useAvisosDoGuia } from 'dashboard/components/autonomia/guide/useAvisosDoGuia';
import wootConstants from 'dashboard/constants/globals';
import { INBOX_EVENTS } from 'dashboard/helper/AnalyticsHelper/events';

import InboxCard from 'dashboard/components-next/Inbox/InboxCard.vue';
import InboxListHeader from './components/InboxListHeader.vue';
import IntersectionObserver from 'dashboard/components/IntersectionObserver.vue';
import CmdBarConversationSnooze from 'dashboard/routes/dashboard/commands/CmdBarConversationSnooze.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import {
  AVISO_DA_RENOVACAO,
  abrirAvisoDaCarteira,
} from '../relacionamentos/carteira/avisoDaRenovacao';
import {
  AVISO_DA_CONEXAO,
  abrirAvisoDaConexao,
} from 'dashboard/components-next/conversa-canal/faixa-whatsapp/avisoDaConexao';
import {
  AVISO_DA_IA_DA_CONTA,
  abrirAvisoDaIaDaConta,
} from 'dashboard/components-next/conversa-canal/ligacao/avisoDaIaDaConta';
import {
  AVISO_DO_PLANO,
  abrirAvisoDoPlano,
} from 'dashboard/routes/dashboard/autonomia/insurance/avisoDoPlano';
import {
  AVISO_DO_PLANO_DA_PROSPECCAO,
  destinoDoAvisoDaProspeccao,
} from 'dashboard/routes/dashboard/autonomia/prospecting/avisoDoPlano';
import {
  AVISO_DO_DIRECT_PARADO,
  AVISO_DO_SITE_NO_AR,
  abrirAvisoDoSiteNoAr,
} from 'dashboard/routes/dashboard/settings/inbox/canal/noSeuSite/avisoDoSiteNoAr';

const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const store = useStore();
const { uiSettings } = useUISettings();
const { abrirNoAviso } = useAvisosDoGuia();

const notificationList = ref(null);
const page = ref(1);
const status = ref('');
const type = ref('');
const sortOrder = ref(wootConstants.INBOX_SORT_BY.NEWEST);
const isInboxContextMenuOpen = ref(false);

const infiniteLoaderOptions = computed(() => ({
  root: notificationList.value,
  rootMargin: '100px 0px 100px 0px',
}));

const meta = useMapGetter('notifications/getMeta');
const uiFlags = useMapGetter('notifications/getUIFlags');
const records = useMapGetter('notifications/getFilteredNotificationsV4');
const inboxById = useMapGetter('inboxes/getInboxById');

const currentConversationId = computed(() => Number(route.params.id));

const inboxFilters = computed(() => ({
  page: page.value,
  status: status.value,
  type: type.value,
  sortOrder: sortOrder.value,
}));

const notifications = computed(() => {
  return records.value(inboxFilters.value);
});

const showEndOfList = computed(() => {
  return uiFlags.value.isAllNotificationsLoaded && !uiFlags.value.isFetching;
});

const showEmptyState = computed(() => {
  return !uiFlags.value.isFetching && !notifications.value.length;
});

const stateInbox = inboxId => {
  return inboxById.value(inboxId);
};

const fetchNotifications = () => {
  page.value = 1;
  store.dispatch('notifications/clear');
  const filter = inboxFilters.value;
  store.dispatch('notifications/index', filter);
};
// O Guia marcou ou apagou: relê aqui, com os filtros da pessoa.
useContaMudou(['notifications'], fetchNotifications);

const scrollActiveIntoView = () => {
  const activeEl = notificationList.value?.querySelector('.inbox-card.active');
  activeEl?.scrollIntoView({ block: 'center', behavior: 'smooth' });
};

const redirectToInbox = () => {
  if (route.name === 'inbox_view') return;
  router.replace({ name: 'inbox_view' });
};

const loadMoreNotifications = () => {
  if (uiFlags.value.isAllNotificationsLoaded) return;

  page.value += 1;
  store.dispatch('notifications/index', {
    page: page.value,
    status: status.value,
    type: type.value,
    sortOrder: sortOrder.value,
  });
};

const markNotificationAsRead = async notificationItem => {
  useTrack(INBOX_EVENTS.MARK_NOTIFICATION_AS_READ);

  const { id, primaryActorId, primaryActorType } = notificationItem;
  try {
    await store.dispatch('notifications/read', {
      id,
      primaryActorId,
      primaryActorType,
      unreadCount: meta.value.unreadCount,
    });

    useAlert(t('INBOX.ALERTS.MARK_AS_READ'));
    store.dispatch('notifications/unReadCount');
  } catch {
    // error
  }
};

const markNotificationAsUnRead = async notificationItem => {
  useTrack(INBOX_EVENTS.MARK_NOTIFICATION_AS_UNREAD);
  redirectToInbox();

  const { id } = notificationItem;

  try {
    await store.dispatch('notifications/unread', { id });
    useAlert(t('INBOX.ALERTS.MARK_AS_UNREAD'));
    store.dispatch('notifications/unReadCount');
  } catch {
    // error
  }
};

const deleteNotification = async notificationItem => {
  useTrack(INBOX_EVENTS.DELETE_NOTIFICATION);
  redirectToInbox();

  try {
    await store.dispatch('notifications/delete', {
      notification: notificationItem,
      unread_count: meta.value.unreadCount,
      count: meta.value.count,
    });

    useAlert(t('INBOX.ALERTS.DELETE'));
  } catch {
    // error
  }
};

const onFilterChange = option => {
  const { STATUS, TYPE, SORT_ORDER } = wootConstants.INBOX_FILTER_TYPE;
  if (option.type === STATUS) {
    status.value = option.selected ? option.key : '';
  }
  if (option.type === TYPE) {
    type.value = option.selected ? option.key : '';
  }
  if (option.type === SORT_ORDER) {
    sortOrder.value = option.key;
  }
  fetchNotifications();
};

const setSavedFilter = () => {
  const { inbox_filter_by: filterBy = {} } = uiSettings.value;
  const { status: savedStatus, type: savedType, sort_by: sortBy } = filterBy;
  status.value = savedStatus;
  type.value = savedType;
  sortOrder.value = sortBy || wootConstants.INBOX_SORT_BY.NEWEST;
  store.dispatch('notifications/setNotificationFilters', inboxFilters.value);
};

// #935 — o aviso do Guia não abre conversa: marca como lido e abre o Guia, onde ele está.
const abrirAvisoDoGuia = async notificationItem => {
  const { id, primaryActorId, primaryActorType } = notificationItem;
  abrirNoAviso();
  try {
    await store.dispatch('notifications/read', {
      id,
      primaryActorId,
      primaryActorType,
      unreadCount: meta.value.unreadCount,
    });
    store.dispatch('notifications/unReadCount');
  } catch {
    // o painel já abriu; marcar como lido fica para a próxima
  }
};

// #2277 — the search by conversation ended: opens Novo público on that search.
const abrirPublicoPelasConversas = async notificationItem => {
  const { id, primaryActorId, primaryActorType } = notificationItem;
  try {
    await store.dispatch('notifications/read', {
      id,
      primaryActorId,
      primaryActorType,
      unreadCount: meta.value.unreadCount,
    });
    store.dispatch('notifications/unReadCount');
  } catch {
    // the screen opens anyway; marking as read waits for the next time
  }
  router.push({
    name: 'campaigns_journey_audience_new',
    query: { busca: String(primaryActorId) },
  });
};

// #2931 — uma automação pede aprovação: abre "Pedidos de aprovação" nesse pedido.
const abrirPedidoDeAprovacao = async notificationItem => {
  const { id, primaryActorId, primaryActorType } = notificationItem;
  try {
    await store.dispatch('notifications/read', {
      id,
      primaryActorId,
      primaryActorType,
      unreadCount: meta.value.unreadCount,
    });
    store.dispatch('notifications/unReadCount');
  } catch {
    // a tela abre mesmo assim; marcar como lido fica para a próxima
  }
  router.push({
    name: 'automacoes_aprovacoes',
    query: { pedido: String(primaryActorId) },
  });
};

const openConversation = async notificationItem => {
  // #2898 — o aviso da carteira de seguros abre a aba Seguros, pelo módulo dele.
  if (notificationItem.notificationType === AVISO_DA_RENOVACAO) {
    await abrirAvisoDaCarteira(notificationItem, { store, router, meta });
    return;
  }
  // #3326 — o aviso de WhatsApp desconectado abre a caixa, pelo módulo dele.
  if (notificationItem.notificationType === AVISO_DA_CONEXAO) {
    await abrirAvisoDaConexao(notificationItem, { store, router, route, meta });
    return;
  }
  // #3508 — o aviso da chave da OpenAI abre a página da chave, pelo módulo dele.
  if (notificationItem.notificationType === AVISO_DA_IA_DA_CONTA) {
    await abrirAvisoDaIaDaConta(notificationItem, { store, router, meta });
    return;
  }
  // #3719 PR 4 — o último dia grátis e a pausa do Agente de Cotação abrem a Cotação.
  if (notificationItem.notificationType === AVISO_DO_PLANO) {
    await abrirAvisoDoPlano(notificationItem, { store, router, meta });
    return;
  }
  // #3912 PR 4 — o da Prospecção abre o começo da Prospecção, com a faixa do plano.
  if (notificationItem.notificationType === AVISO_DO_PLANO_DA_PROSPECCAO) {
    await abrirAvisoDoPlano(notificationItem, {
      store,
      router,
      meta,
      destino: destinoDoAvisoDaProspeccao(store),
    });
    return;
  }
  // #3931 — o chat do site apareceu no site: abre o canal, pelo módulo dele.
  if (
    [AVISO_DO_SITE_NO_AR, AVISO_DO_DIRECT_PARADO].includes(
      notificationItem.notificationType
    )
  ) {
    await abrirAvisoDoSiteNoAr(notificationItem, {
      store,
      router,
      route,
      meta,
    });
    return;
  }
  if (notificationItem.notificationType === 'automacao_aprovacao') {
    await abrirPedidoDeAprovacao(notificationItem);
    return;
  }
  if (notificationItem.notificationType === 'guide_alert') {
    await abrirAvisoDoGuia(notificationItem);
    return;
  }
  if (notificationItem.notificationType === 'conversation_audience_ready') {
    await abrirPublicoPelasConversas(notificationItem);
    return;
  }
  const {
    id,
    primaryActorId,
    primaryActorType,
    primaryActor: { inboxId, id: conversationId },
    notificationType,
  } = notificationItem;

  if (route.params.id === String(conversationId)) return;

  useTrack(INBOX_EVENTS.OPEN_CONVERSATION_VIA_INBOX, {
    notificationType,
  });

  try {
    await store.dispatch('notifications/read', {
      id,
      primaryActorId,
      primaryActorType,
      unreadCount: meta.value.unreadCount,
    });

    // to update the unread count in the store realtime
    store.dispatch('notifications/unReadCount');

    router.push({
      name: 'inbox_view_conversation',
      params: { inboxId, type: 'conversation', id: conversationId },
    });
  } catch {
    // error
  }
};

watch(
  inboxFilters,
  (newVal, oldVal) => {
    if (newVal !== oldVal) {
      store.dispatch('notifications/updateNotificationFilters', newVal);
    }
  },
  { deep: true }
);

watch(currentConversationId, () => {
  nextTick(scrollActiveIntoView);
});

onMounted(() => {
  scrollActiveIntoView();
  setSavedFilter();
  fetchNotifications();
});
</script>

<template>
  <section class="flex w-full h-full min-w-0 bg-n-surface-1">
    <div
      class="flex flex-col h-full w-full lg:min-w-[340px] lg:max-w-[340px] ltr:border-r rtl:border-l border-n-weak"
      :class="!currentConversationId ? 'flex' : 'hidden xl:flex'"
    >
      <InboxListHeader
        :is-context-menu-open="isInboxContextMenuOpen"
        @filter="onFilterChange"
        @redirect="redirectToInbox"
      />
      <div
        ref="notificationList"
        class="flex flex-col gap-0.5 w-full h-[calc(100%-56px)] pb-4 overflow-x-hidden px-2 overflow-y-auto divide-y divide-n-weak [&>*:hover]:!border-y-transparent [&>*.active]:!border-y-transparent [&>*:hover+*]:!border-t-transparent [&>*.active+*]:!border-t-transparent"
      >
        <InboxCard
          v-for="notificationItem in notifications"
          :key="notificationItem.id"
          :inbox-item="notificationItem"
          :state-inbox="stateInbox(notificationItem.primaryActor?.inboxId)"
          class="inbox-card rounded-none hover:rounded-lg hover:bg-n-alpha-1 dark:hover:bg-n-alpha-3"
          :class="
            notificationItem.primaryActorType === 'Conversation' &&
            currentConversationId === notificationItem.primaryActor?.id
              ? 'bg-n-alpha-1 dark:bg-n-alpha-3 !rounded-lg active'
              : ''
          "
          @mark-notification-as-read="markNotificationAsRead"
          @mark-notification-as-un-read="markNotificationAsUnRead"
          @delete-notification="deleteNotification"
          @context-menu-open="isInboxContextMenuOpen = true"
          @context-menu-close="isInboxContextMenuOpen = false"
          @click="openConversation(notificationItem)"
        />
        <div v-if="uiFlags.isFetching" class="flex justify-center my-4">
          <Spinner class="text-n-brand" />
        </div>
        <p
          v-if="showEmptyState"
          class="p-4 text-sm font-medium text-center text-n-slate-10"
        >
          {{ $t('INBOX.LIST.NO_NOTIFICATIONS') }}
        </p>
        <IntersectionObserver
          v-if="!showEndOfList && !uiFlags.isFetching"
          :options="infiniteLoaderOptions"
          @observed="loadMoreNotifications"
        />
      </div>
    </div>
    <router-view />
    <CmdBarConversationSnooze />
  </section>
</template>
