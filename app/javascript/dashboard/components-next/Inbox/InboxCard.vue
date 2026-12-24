<script setup>
import { computed, ref, onBeforeMount } from 'vue';
import { useI18n } from 'vue-i18n';
import { getInboxIconByType, tipoDoIconeDaCaixa } from 'dashboard/helper/inbox';
import { dynamicTime, shortTimestamp } from 'shared/helpers/timeHelper';
import { useExactTimestamp } from 'shared/composables/useExactTimestamp';
import {
  snoozedReopenTimeToTimestamp,
  shortenSnoozeTime,
} from 'dashboard/helper/snoozeHelpers';
import { NOTIFICATION_TYPES_MAPPING } from 'dashboard/routes/dashboard/inbox/helpers/InboxViewHelpers';
import { AVISO_DA_CONEXAO } from 'dashboard/components-next/conversa-canal/faixa-whatsapp/avisoDaConexao';
import { AVISO_DA_IA_DA_CONTA } from 'dashboard/components-next/conversa-canal/ligacao/avisoDaIaDaConta';
import { AVISO_DO_PLANO } from 'dashboard/routes/dashboard/autonomia/insurance/avisoDoPlano';
import { AVISO_DO_PLANO_DA_PROSPECCAO } from 'dashboard/routes/dashboard/autonomia/prospecting/avisoDoPlano';
import {
  AVISO_DO_DIRECT_PARADO,
  AVISO_DO_SITE_NO_AR,
} from 'dashboard/routes/dashboard/settings/inbox/canal/noSeuSite/avisoDoSiteNoAr';

import Icon from 'dashboard/components-next/icon/Icon.vue';
import Avatar from 'dashboard/components-next/avatar/Avatar.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import CardPriorityIcon from 'dashboard/components-next/Conversation/ConversationCard/CardPriorityIcon.vue';
import SLACardLabel from 'dashboard/components-next/Conversation/ConversationCard/SLACardLabel.vue';
import InboxContextMenu from 'dashboard/routes/dashboard/inbox/components/InboxContextMenu.vue';

const props = defineProps({
  inboxItem: { type: Object, default: () => ({}) },
  stateInbox: { type: Object, default: () => ({}) },
});

const emit = defineEmits([
  'click',
  'contextMenuOpen',
  'contextMenuClose',
  'markNotificationAsRead',
  'markNotificationAsUnRead',
  'deleteNotification',
]);

const exactTimestamp = useExactTimestamp();

const { t } = useI18n();

const isContextMenuOpen = ref(false);
const contextMenuPosition = ref({ x: null, y: null });
const slaCardLabel = ref(null);

const getMessageClasses = {
  emphasis: 'text-sm font-medium text-n-slate-11',
  emphasisUnread: 'text-sm font-medium text-n-slate-12',
  normal: 'text-sm font-normal text-n-slate-11',
  normalUnread: 'text-sm text-n-slate-12',
};

const primaryActor = computed(() => props.inboxItem?.primaryActor);
const isAvailable = computed(
  () => props.inboxItem?.available !== false && !!primaryActor.value
);
const meta = computed(() => primaryActor.value?.meta);
// #935 — o aviso do Guia não é de uma conversa: não tem remetente.
const assigneeMeta = computed(() => meta.value?.sender || {});
// Fork (#3617): o aviso de conversa que saiu do alcance não abre; o botão de apagar fica à vista (no toque não há o
// menu do botão direito). Ele continua na contagem, como no upstream (#16895), e some dela ao ser apagado.
const isUnread = computed(() => !props.inboxItem?.readAt);
// #3326 e #3931 — nem os do canal (a conexão do WhatsApp, o chat que apareceu no site): no lugar da foto vai o ícone da
// caixa, e o texto precisa de uma linha a mais.
const doCanal = computed(() =>
  [AVISO_DA_CONEXAO, AVISO_DO_SITE_NO_AR, AVISO_DO_DIRECT_PARADO].includes(
    props.inboxItem?.notificationType
  )
);
// #3508 — nem o da chave da OpenAI da conta: no lugar da foto vai o ícone da chave.
const daIaDaConta = computed(
  () => props.inboxItem?.notificationType === AVISO_DA_IA_DA_CONTA
);
// #3719 PR 4 — nem o do Agente de Cotação: no lugar da foto vai o escudo da Cotação.
const daCotacao = computed(
  () => props.inboxItem?.notificationType === AVISO_DO_PLANO
);
// #3912 PR 4 — nem o da Prospecção: no lugar da foto vai a lupa da Prospecção.
const daProspeccao = computed(
  () => props.inboxItem?.notificationType === AVISO_DO_PLANO_DA_PROSPECCAO
);
// Os avisos da conta (sem conversa nem caixa): ícone próprio no lugar da foto, texto de três linhas.
const iconeDaConta = computed(() => {
  if (daCotacao.value) return 'i-lucide-shield-check';
  if (daProspeccao.value) return 'i-lucide-search';
  return daIaDaConta.value ? 'i-lucide-key-round' : '';
});
const inbox = computed(() => props.stateInbox);

const inboxIcon = computed(() => {
  const { medium, voiceEnabled } = inbox.value;
  return getInboxIconByType(
    tipoDoIconeDaCaixa(inbox.value),
    medium,
    'fill',
    voiceEnabled
  );
});

const hasSlaThreshold = computed(() => {
  return slaCardLabel.value?.hasSlaThreshold && primaryActor.value?.slaPolicyId;
});

const lastActivityAt = computed(() => {
  const timestamp = props.inboxItem?.lastActivityAt;
  return timestamp ? shortTimestamp(dynamicTime(timestamp)) : '';
});

const menuItems = computed(() => {
  const deleteItem = {
    key: 'delete',
    icon: 'delete',
    label: t('INBOX.MENU_ITEM.DELETE'),
  };
  if (!isAvailable.value) return [deleteItem];

  return [
    {
      key: isUnread.value ? 'mark_as_read' : 'mark_as_unread',
      icon: isUnread.value ? 'mail' : 'mail-unread',
      label: t(`INBOX.MENU_ITEM.MARK_AS_${isUnread.value ? 'READ' : 'UNREAD'}`),
    },
    deleteItem,
  ];
});

const messageClasses = computed(() => ({
  emphasis: isUnread.value
    ? getMessageClasses.emphasisUnread
    : getMessageClasses.emphasis,
  normal: isUnread.value
    ? getMessageClasses.normalUnread
    : getMessageClasses.normal,
}));

const messageParts = computed(() => {
  if (!isAvailable.value) {
    return {
      senderLabel: '',
      message: t('INBOX.LIST.CONVERSATION_UNAVAILABLE'),
    };
  }

  const body = props.inboxItem?.pushMessageBody || '';
  // Os avisos da conta não têm remetente: o texto que tem dois-pontos ("…em pausa: os dias grátis acabaram") não vira
  // nome em negrito (#3912 PR 4).
  if (iconeDaConta.value) return { senderLabel: '', message: body };
  if (body.startsWith(': ')) {
    return { senderLabel: '', message: body.slice(2) };
  }

  const match = body.match(/^[^:]+:/);
  const senderLabel = match ? match[0] : '';
  return { senderLabel, message: body.slice(senderLabel.length) };
});

const notificationDetails = computed(() => {
  const type = props.inboxItem?.notificationType?.toUpperCase() || '';
  const [icon = '', color = 'text-n-blue-11'] =
    NOTIFICATION_TYPES_MAPPING[type] || [];
  return { text: type ? t(`INBOX.TYPES_NEXT.${type}`) : '', icon, color };
});

const snoozedUntilTime = computed(() => {
  const { snoozedUntil } = props.inboxItem;
  if (!snoozedUntil) return null;
  return shortenSnoozeTime(
    dynamicTime(snoozedReopenTimeToTimestamp(snoozedUntil))
  );
});

const hasLastSnoozed = computed(() => props.inboxItem?.meta?.lastSnoozedAt);

const snoozedText = computed(() => {
  return !hasLastSnoozed.value
    ? t('INBOX.TYPES_NEXT.SNOOZED_UNTIL', {
        time: shortTimestamp(snoozedUntilTime.value),
      })
    : t('INBOX.TYPES_NEXT.SNOOZED_ENDS');
});

const contextMenuActions = {
  close: () => {
    isContextMenuOpen.value = false;
    contextMenuPosition.value = { x: null, y: null };
    emit('contextMenuClose');
  },
  open: e => {
    e.preventDefault();
    contextMenuPosition.value = {
      x: e.pageX || e.clientX,
      y: e.pageY || e.clientY,
    };
    isContextMenuOpen.value = true;
    emit('contextMenuOpen');
  },
  handle: key => {
    const actions = {
      mark_as_read: () => emit('markNotificationAsRead', props.inboxItem),
      mark_as_unread: () => emit('markNotificationAsUnRead', props.inboxItem),
      delete: () => emit('deleteNotification', props.inboxItem),
    };
    actions[key]?.();
  },
};

onBeforeMount(contextMenuActions.close);
</script>

<template>
  <div
    :role="isAvailable ? 'button' : undefined"
    class="flex flex-col w-full gap-1 p-3 transition-all duration-300 ease-in-out"
    :class="{ 'cursor-pointer': isAvailable }"
    @contextmenu="contextMenuActions.open($event)"
    @click="isAvailable && emit('click')"
  >
    <div class="flex items-start gap-2">
      <span
        v-if="doCanal"
        class="grid mt-1 rounded-full shrink-0 place-content-center size-5 bg-n-alpha-2"
      >
        <Icon :icon="inboxIcon" class="size-3 text-n-slate-11" />
      </span>
      <span
        v-else-if="iconeDaConta"
        class="grid mt-1 rounded-full shrink-0 place-content-center size-5 bg-n-alpha-2"
        :data-aviso-da-ia-da-conta="daIaDaConta || undefined"
        :data-aviso-da-cotacao="daCotacao || undefined"
        :data-aviso-da-prospeccao="daProspeccao || undefined"
      >
        <Icon :icon="iconeDaConta" class="size-3 text-n-slate-11" />
      </span>
      <Avatar
        v-else
        :name="assigneeMeta?.name || ''"
        :src="assigneeMeta?.thumbnail"
        :size="20"
        rounded-full
        class="mt-1"
      />
      <p
        class="mb-0 [overflow-wrap:anywhere]"
        :class="doCanal || iconeDaConta ? 'line-clamp-3' : 'line-clamp-2'"
      >
        <template v-if="isUnread">
          <span
            class="inline-flex flex-shrink-0 w-2 h-2 mb-px rounded-full bg-n-iris-10 ltr:mr-1 rtl:ml-1"
          />{{ ' ' }}
        </template>
        <span :class="messageClasses.normal">
          <span
            v-if="messageParts.senderLabel"
            :class="messageClasses.emphasis"
          >
            {{ messageParts.senderLabel }}
          </span>
          <span>{{ messageParts.message }}</span>
        </span>
      </p>
    </div>
    <div class="flex items-center justify-between h-6 gap-2">
      <div class="flex items-center flex-1 min-w-0 gap-1">
        <div
          v-if="snoozedUntilTime || hasLastSnoozed"
          class="flex items-center w-full min-w-0 gap-2 ltr:pl-1 rtl:pr-1"
        >
          <Icon
            :icon="
              !hasLastSnoozed
                ? 'i-lucide-alarm-clock-plus'
                : 'i-lucide-alarm-clock-off'
            "
            class="flex-shrink-0 size-4"
            :class="!isUnread ? 'text-n-slate-11' : 'text-n-blue-11'"
          />
          <span
            class="text-xs font-medium truncate"
            :class="!isUnread ? 'text-n-slate-11' : 'text-n-blue-11'"
          >
            {{ snoozedText }}
          </span>
        </div>
        <div
          v-else-if="notificationDetails.text"
          class="flex items-center w-full min-w-0 gap-2 ltr:pl-1 rtl:pr-1"
        >
          <Icon
            :icon="notificationDetails.icon"
            :class="isUnread ? notificationDetails.color : 'text-n-slate-11'"
            class="flex-shrink-0 size-4"
          />
          <span
            class="text-xs font-medium truncate"
            :class="isUnread ? notificationDetails.color : 'text-n-slate-11'"
          >
            {{ notificationDetails.text }}
          </span>
        </div>
      </div>
      <div class="flex items-center flex-shrink-0 gap-2">
        <SLACardLabel
          v-if="isAvailable"
          v-show="hasSlaThreshold"
          ref="slaCardLabel"
          :conversation="primaryActor"
          class="[&>span]:text-xs"
          :class="
            !isUnread && '[&>span]:text-n-slate-11 [&>div>svg]:fill-n-slate-11'
          "
        />
        <div v-if="hasSlaThreshold" class="w-px h-3 rounded-sm bg-n-slate-4" />
        <CardPriorityIcon
          v-if="primaryActor?.priority"
          :priority="primaryActor?.priority"
          class="[&>svg]:size-4"
        />
        <div
          v-if="isAvailable && inboxIcon && !iconeDaConta"
          v-tooltip.left="inbox?.name"
          class="flex items-center justify-center flex-shrink-0 rounded-full bg-n-alpha-2 size-4"
        >
          <Icon
            :icon="inboxIcon"
            class="flex-shrink-0 text-n-slate-11 size-2.5"
          />
        </div>
        <span
          v-tooltip.top="{
            content: exactTimestamp(inboxItem?.lastActivityAt),
            delay: { show: 500, hide: 0 },
          }"
          class="text-xs text-n-slate-10"
        >
          {{ lastActivityAt }}
        </span>
      </div>
    </div>
    <div v-if="!isAvailable" class="ltr:ml-7 rtl:mr-7" @click.stop>
      <Button
        :label="t('INBOX.LIST.DELETE_UNAVAILABLE')"
        icon="i-lucide-trash-2"
        sm
        slate
        outline
        class="min-h-11"
        @click="emit('deleteNotification', inboxItem)"
      />
    </div>
    <InboxContextMenu
      v-if="isContextMenuOpen"
      :context-menu-position="contextMenuPosition"
      :menu-items="menuItems"
      @close="contextMenuActions.close"
      @select-action="contextMenuActions.handle"
    />
  </div>
</template>
