<script setup>
import { computed, ref, watch } from 'vue';
import { useStore } from 'dashboard/composables/store';
import { useI18n } from 'vue-i18n';
import {
  getVoiceCallProvider,
  VOICE_CALL_PROVIDERS,
} from 'dashboard/helper/inbox';
import {
  VOICE_CALL_DIRECTION,
  VOICE_CALL_OUTBOUND_INIT_STATUS,
} from 'dashboard/components-next/message/constants';
import { useWhatsappCallSession } from 'dashboard/composables/useWhatsappCallSession';
import { useCallsStore } from 'dashboard/stores/calls';
import { useMapGetter } from 'dashboard/composables/store';
import { useAccount } from 'dashboard/composables/useAccount';
import { useLocale } from 'shared/composables/useLocale';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import { useAlert } from 'dashboard/composables';
import { ExceptionWithMessage } from 'shared/helpers/CustomErrors';
import NextButton from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';

const props = defineProps({
  inbox: {
    type: Object,
    default: () => ({}),
  },
  chat: {
    type: Object,
    default: () => ({}),
  },
});

const { t } = useI18n();
const { resolvedLocale } = useLocale();
const store = useStore();
const callsStore = useCallsStore();
const whatsappCallSession = useWhatsappCallSession();
const contactsUiFlags = useMapGetter('contacts/getUIFlags');
const { isCloudFeatureEnabled } = useAccount();

const voiceCallProvider = computed(() => getVoiceCallProvider(props.inbox));
const isVoiceCallInbox = computed(
  () =>
    voiceCallProvider.value !== null &&
    isCloudFeatureEnabled(FEATURE_FLAGS.CHANNEL_VOICE)
);
const isAnonymousCaller = computed(() => !!props.chat.anonymous_caller);
const isWhatsappVoiceInbox = computed(
  () => voiceCallProvider.value === VOICE_CALL_PROVIDERS.WHATSAPP
);

const isCallButtonDisabled = computed(() => {
  if (callsStore.hasActiveCall || callsStore.hasIncomingCall) return true;
  if (isWhatsappVoiceInbox.value) {
    return whatsappCallSession.isInitiating.value;
  }
  return contactsUiFlags.value?.isInitiatingCall || false;
});

const isCallButtonLoading = computed(() =>
  isWhatsappVoiceInbox.value
    ? whatsappCallSession.isInitiating.value
    : !!contactsUiFlags.value?.isInitiatingCall
);

const getContact = useMapGetter('contacts/getContact');

// Saved from the customer's WhatsApp answer; with it, the call connects without a permission request
const callbackPermission = computed(() => {
  const sender = props.chat?.meta?.sender;
  const attributes =
    getContact.value?.(sender?.id)?.additional_attributes ||
    sender?.additional_attributes;
  return attributes?.whatsapp_call_permissions?.[props.inbox?.id];
});

const permissionExpiresAt = computed(() =>
  Date.parse(callbackPermission.value?.expires_at)
);
// Função, não computed: a validade é conferida na hora do toque (a conversa pode ficar aberta até ela vencer).
const hasCallbackPermission = () =>
  !!callbackPermission.value?.permanent ||
  permissionExpiresAt.value > Date.now();

const whatsappCallTooltip = computed(() => {
  if (callbackPermission.value?.permanent) {
    return t('CONVERSATION.HEADER.WHATSAPP_CALL_CAN_CALL_BACK');
  }
  if (hasCallbackPermission()) {
    // Fork (#3617): a data no idioma da conta (o formato fixo do upstream saía com o mês em inglês).
    return t('CONVERSATION.HEADER.WHATSAPP_CALL_CAN_CALL_BACK_UNTIL', {
      date: new Intl.DateTimeFormat(resolvedLocale.value, {
        day: '2-digit',
        month: '2-digit',
      }).format(new Date(permissionExpiresAt.value)),
    });
  }
  return t('CONVERSATION.HEADER.WHATSAPP_CALL');
});

const callButtonTooltip = computed(() =>
  isWhatsappVoiceInbox.value
    ? whatsappCallTooltip.value
    : t('CONVERSATION.HEADER.VOICE_CALL')
);

const startWhatsappCall = async () => {
  if (whatsappCallSession.isInitiating.value) return;
  try {
    const response = await whatsappCallSession.initiateOutboundCall({
      conversationId: props.chat.id,
    });

    // Composable returns LOCKED when init is already in flight or a call is
    // active; soft no-op so a parallel click doesn't trigger a banner.
    if (response?.status === VOICE_CALL_OUTBOUND_INIT_STATUS.LOCKED) return;
    // Permission template path returns no call id — show banner, no widget yet.
    if (!response?.id) {
      const status = response?.status;
      const messageKey =
        status === VOICE_CALL_OUTBOUND_INIT_STATUS.PERMISSION_PENDING
          ? 'CONVERSATION.HEADER.WHATSAPP_CALL_PERMISSION_PENDING'
          : 'CONVERSATION.HEADER.WHATSAPP_CALL_PERMISSION_REQUESTED';
      useAlert(t(messageKey));
      return;
    }

    // Stay non-active until Meta delivers the connect webhook (sdp_answer);
    // flipping to active here would start the duration timer before pickup.
    callsStore.addCall({
      callSid: response.call_id,
      callId: response.id,
      conversationId: props.chat.id,
      inboxId: props.inbox?.id,
      callDirection: VOICE_CALL_DIRECTION.OUTBOUND,
      provider: VOICE_CALL_PROVIDERS.WHATSAPP,
    });
  } catch (error) {
    useAlert(
      error?.response?.data?.error ||
        error?.message ||
        t('CONVERSATION.HEADER.WHATSAPP_CALL_FAILED')
    );
  }
};

const startTwilioCall = async () => {
  if (contactsUiFlags.value?.isInitiatingCall) return;
  try {
    const response = await store.dispatch('contacts/initiateCall', {
      contactId: props.chat?.meta?.sender?.id,
      inboxId: props.inbox?.id,
      conversationId: props.chat.id,
    });

    callsStore.addCall({
      callSid: response?.call_sid,
      conversationId: response?.conversation_id ?? props.chat.id,
      inboxId: props.inbox?.id,
      callDirection: VOICE_CALL_DIRECTION.OUTBOUND,
      provider: VOICE_CALL_PROVIDERS.TWILIO,
    });
  } catch (error) {
    useAlert(
      error instanceof ExceptionWithMessage
        ? error.data
        : t('CONVERSATION.HEADER.VOICE_CALL_FAILED')
    );
  }
};

// Fork (#3617): sem a permissão do cliente, o toque manda a ele um pedido no WhatsApp. Antes disso, a pessoa vê o que
// vai acontecer e confirma; com a permissão, a ligação sai direto.
const permissionDialog = ref(null);
// A conversa mudou com o diálogo aberto: o pedido não pode sair para a conversa nova.
watch(
  () => props.chat?.id,
  () => permissionDialog.value?.close()
);
const confirmPermissionRequest = () => {
  permissionDialog.value?.close();
  // Entrou uma ligação enquanto o diálogo estava aberto: o botão de ligar já estaria desligado.
  if (isCallButtonDisabled.value) return;
  startWhatsappCall();
};

const startCall = () => {
  if (isWhatsappVoiceInbox.value) {
    if (!hasCallbackPermission()) {
      permissionDialog.value?.open();
      return undefined;
    }
    return startWhatsappCall();
  }
  return startTwilioCall();
};
</script>

<template>
  <template v-if="isVoiceCallInbox && !isAnonymousCaller">
    <NextButton
      v-tooltip.bottom="callButtonTooltip"
      sm
      ghost
      slate
      icon="i-lucide-phone"
      class="min-w-11 min-h-11"
      :aria-label="callButtonTooltip"
      :is-loading="isCallButtonLoading"
      :disabled="isCallButtonDisabled"
      @click="startCall"
    />
    <Dialog
      v-if="isWhatsappVoiceInbox"
      ref="permissionDialog"
      type="edit"
      :title="t('CONVERSATION.HEADER.WHATSAPP_CALL_ASK_TITLE')"
      :description="t('CONVERSATION.HEADER.WHATSAPP_CALL_ASK_DESCRIPTION')"
      :confirm-button-label="t('CONVERSATION.HEADER.WHATSAPP_CALL_ASK_CONFIRM')"
      :cancel-button-label="t('CONVERSATION.HEADER.WHATSAPP_CALL_ASK_CANCEL')"
      @confirm="confirmPermissionRequest"
    />
  </template>
  <template v-else />
</template>
