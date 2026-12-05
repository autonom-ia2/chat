<script>
import { mapGetters } from 'vuex';
import { computed } from 'vue';
import { useMediaQuery } from '@vueuse/core';
import { useAoFicar } from 'dashboard/composables/useAoFicar';
import { useBuscaNaConversa } from 'dashboard/components-next/conversa-canal/busca/useBuscaNaConversa';
import ConversationHeader from './ConversationHeader.vue';
import DashboardAppFrame from '../DashboardApp/Frame.vue';
import EmptyState from './EmptyState/EmptyState.vue';
import MessagesView from './MessagesView.vue';
import BuscaNaConversaAberta from 'dashboard/components-next/conversa-canal/busca/BuscaNaConversaAberta.vue';

export default {
  components: {
    ConversationHeader,
    DashboardAppFrame,
    EmptyState,
    MessagesView,
    BuscaNaConversaAberta,
  },
  props: {
    inboxId: {
      type: [Number, String],
      default: '',
      required: false,
    },
    isInboxView: {
      type: Boolean,
      default: false,
    },
    isContactPanelOpen: {
      type: Boolean,
      default: true,
    },
    isOnExpandedLayout: {
      type: Boolean,
      default: true,
    },
  },
  setup() {
    // #3408: no celular a busca cobre a conversa; o que fica atrás sai do alcance do Tab e do leitor de tela.
    const { aberta } = useBuscaNaConversa();
    const noCelular = useMediaQuery('(max-width: 767px)');
    const buscaCobreTudo = computed(() => aberta.value && noCelular.value);
    return { aoFicar: useAoFicar(), buscaCobreTudo };
  },
  data() {
    return { activeIndex: 0 };
  },
  computed: {
    ...mapGetters({
      currentChat: 'getSelectedChat',
      dashboardApps: 'dashboardApps/getRecords',
    }),
    dashboardAppTabs() {
      return [
        {
          key: 'messages',
          index: 0,
          name: this.$t('CONVERSATION.DASHBOARD_APP_TAB_MESSAGES'),
        },
        ...this.dashboardApps.map((dashboardApp, index) => ({
          key: `dashboard-${dashboardApp.id}`,
          index: index + 1,
          name: dashboardApp.title,
        })),
      ];
    },
    showContactPanel() {
      return this.isContactPanelOpen && this.currentChat.id;
    },
  },
  watch: {
    'currentChat.inbox_id': {
      immediate: true,
      handler() {
        this.aoFicar(this.fetchAssignableAgents);
      },
    },
    'currentChat.id'() {
      this.aoFicar(this.fetchLabels);
      this.activeIndex = 0;
    },
  },
  mounted() {
    this.aoFicar(this.fetchLabels);
    this.$store.dispatch('dashboardApps/get');
  },
  methods: {
    fetchAssignableAgents() {
      if (this.currentChat.inbox_id && this.currentChat.id) {
        this.$store.dispatch('inboxAssignableAgents/fetch', {
          inboxIds: [this.currentChat.inbox_id],
          includeAIAssignees: true,
        });
      }
    },
    fetchLabels() {
      if (!this.currentChat.id) {
        return;
      }
      this.$store.dispatch('conversationLabels/get', this.currentChat.id);
    },
    onDashboardAppTabChange(index) {
      this.activeIndex = index;
    },
  },
};
</script>

<template>
  <div
    class="conversation-details-wrap flex flex-col min-w-0 w-full bg-n-surface-1 relative"
    :class="{
      'border-l rtl:border-l-0 rtl:border-r border-n-weak': !isOnExpandedLayout,
    }"
  >
    <ConversationHeader
      v-if="currentChat.id"
      :chat="currentChat"
      :show-back-button="isOnExpandedLayout && !isInboxView"
      :inert="buscaCobreTudo"
      :class="{
        'border-b border-b-n-weak !pt-2': !dashboardApps.length,
      }"
    />
    <woot-tabs
      v-if="dashboardApps.length && currentChat.id"
      :index="activeIndex"
      class="h-10"
      @change="onDashboardAppTabChange"
    >
      <woot-tabs-item
        v-for="tab in dashboardAppTabs"
        :key="tab.key"
        :index="tab.index"
        :name="tab.name"
        :show-badge="false"
        is-compact
      />
    </woot-tabs>
    <div v-show="!activeIndex" class="flex h-full min-h-0 m-0">
      <MessagesView
        v-if="currentChat.id"
        :inbox-id="inboxId"
        :is-inbox-view="isInboxView"
        :inert="buscaCobreTudo"
      />
      <!-- #3408: a lupa do topo abre aqui o "Buscar mensagens" (no celular, por cima da conversa inteira). -->
      <BuscaNaConversaAberta v-if="currentChat.id" />
      <EmptyState
        v-if="!currentChat.id && !isInboxView"
        :is-on-expanded-layout="isOnExpandedLayout"
      />
      <slot />
    </div>
    <DashboardAppFrame
      v-for="(dashboardApp, index) in dashboardApps"
      v-show="activeIndex - 1 === index"
      :key="currentChat.id + '-' + dashboardApp.id"
      :is-visible="activeIndex - 1 === index"
      :config="dashboardApps[index].content"
      :position="index"
      :current-chat="currentChat"
    />
  </div>
</template>
