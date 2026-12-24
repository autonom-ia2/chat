<script>
import { mapGetters } from 'vuex';
import { useAdmin } from 'dashboard/composables/useAdmin';
import { useAccount } from 'dashboard/composables/useAccount';
import { useCopilotAskBar } from 'dashboard/composables/useCopilotAskBar';
import PrimeirosPassosPorta from 'dashboard/components-next/onboarding/PrimeirosPassosPorta.vue';
import EmptyStateMessage from './EmptyStateMessage.vue';
import TelaInicial from 'dashboard/components-next/tela-inicial/TelaInicial.vue';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';

export default {
  components: {
    PrimeirosPassosPorta,
    EmptyStateMessage,
    TelaInicial,
  },
  props: {
    isOnExpandedLayout: {
      type: Boolean,
      default: false,
    },
  },
  setup() {
    const { isAdmin } = useAdmin();

    const { accountScopedUrl, isCloudFeatureEnabled } = useAccount();
    const { showAskBar } = useCopilotAskBar();

    return {
      isAdmin,
      accountScopedUrl,
      isCloudFeatureEnabled,
      showAskBar,
    };
  },
  computed: {
    ...mapGetters({
      currentChat: 'getSelectedChat',
      allConversations: 'getAllConversations',
      inboxesList: 'inboxes/getInboxes',
      uiFlags: 'inboxes/getUIFlags',
      loadingChatList: 'getChatListLoadingStatus',
    }),
    loadingIndicatorMessage() {
      if (this.uiFlags.isFetching) {
        return this.$t('CONVERSATION.LOADING_INBOXES');
      }
      return this.$t('CONVERSATION.LOADING_CONVERSATIONS');
    },
    conversationMissingMessage() {
      if (this.isOnExpandedLayout) {
        return this.$t('CONVERSATION.404');
      }
      return this.showAskBar
        ? this.$t('CONVERSATION.SELECT_OR_ASK_COPILOT')
        : this.$t('CONVERSATION.SELECT_A_CONVERSATION');
    },
    // #1801: com a flag ligada na conta e caixa conectada, o resumo do dia no lugar do aviso. Fica
    // na tela enquanto a lista carrega (troca de aba, rolagem), sem piscar o spinner por cima.
    temTelaInicial() {
      return (
        !this.isOnExpandedLayout &&
        this.inboxesList.length > 0 &&
        this.isCloudFeatureEnabled(FEATURE_FLAGS.TELA_INICIAL_RESUMO)
      );
    },
    newInboxURL() {
      return this.accountScopedUrl('settings/inboxes/new');
    },
    emptyClassName() {
      if (
        !this.inboxesList.length &&
        !this.uiFlags.isFetching &&
        !this.loadingChatList &&
        this.isAdmin
      ) {
        return 'h-full overflow-auto w-full';
      }
      return 'flex-1 min-w-0 px-0 flex flex-col items-center justify-center h-full bg-n-surface-1';
    },
  },
};
</script>

<template>
  <div v-if="temTelaInicial" :class="emptyClassName">
    <TelaInicial />
  </div>
  <div v-else :class="emptyClassName">
    <woot-loading-state
      v-if="uiFlags.isFetching || loadingChatList"
      :message="loadingIndicatorMessage"
    />
    <!-- No inboxes attached -->
    <div
      v-if="!inboxesList.length && !uiFlags.isFetching && !loadingChatList"
      class="clearfix mx-auto"
    >
      <PrimeirosPassosPorta v-if="isAdmin" na-conversa />
      <EmptyStateMessage v-else :message="$t('CONVERSATION.NO_INBOX_AGENT')" />
    </div>
    <!-- Show empty state images if not loading -->

    <div
      v-else-if="!uiFlags.isFetching && !loadingChatList"
      class="flex flex-col items-center justify-center w-full h-full"
    >
      <!-- No conversations available -->
      <EmptyStateMessage
        v-if="!allConversations.length"
        :message="$t('CONVERSATION.NO_MESSAGE_1')"
        :show-ask-bar="showAskBar"
      />
      <EmptyStateMessage
        v-else-if="allConversations.length && !currentChat.id"
        :message="conversationMissingMessage"
        :show-ask-bar="showAskBar"
      />
    </div>
  </div>
</template>
