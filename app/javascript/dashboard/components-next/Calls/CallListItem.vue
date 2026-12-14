<script setup>
import { computed } from 'vue';
import { useRoute } from 'vue-router';
import { useI18n } from 'vue-i18n';
import { quandoFoiALigacao } from 'dashboard/components-next/conversa-canal/ligacao/ligacao';
import { useExactTimestamp } from 'shared/composables/useExactTimestamp';
import { getInboxVoiceIcon } from 'dashboard/helper/inbox';
import Avatar from 'dashboard/components-next/avatar/Avatar.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import AudioPlayer from 'dashboard/components-next/audio/AudioPlayer.vue';
import {
  VOICE_CALL_DIRECTION,
  VOICE_CALL_STATUS,
} from 'dashboard/components-next/message/constants';
import CallStatusBadge from './CallStatusBadge.vue';
import { CALL_KIND, getCallKind } from './constants';

const props = defineProps({
  call: {
    type: Object,
    required: true,
  },
});

const exactTimestamp = useExactTimestamp();

const { t, locale } = useI18n();
const route = useRoute();

const kind = computed(() => getCallKind(props.call));

const contactName = computed(() => {
  if (!props.call.contact) return t('CALLS_PAGE.ROW.DELETED_CONTACT');
  return (
    props.call.contact.name ||
    props.call.contact.phoneNumber ||
    ''
  ).replace(/^\+/, '');
});

// Ligação feita pela caixa WAHA (#3509) que não virou conversa: o motivo, ao lado de quem ligou.
const MOTIVO_DO_MOTOR = {
  busy: 'LIGACAO_NO_PAINEL.CONVERSA.MOTIVO_OCUPADO',
  rejected_remote: 'LIGACAO_NO_PAINEL.CONVERSA.MOTIVO_RECUSADA',
  ringing_timeout: 'LIGACAO_NO_PAINEL.CONVERSA.MOTIVO_NAO_ATENDEU',
  unreachable: 'LIGACAO_NO_PAINEL.CONVERSA.MOTIVO_NAO_CHEGOU',
  cancelled_here: 'LIGACAO_NO_PAINEL.CONVERSA.MOTIVO_CANCELADA',
  agent_disconnected: 'LIGACAO_NO_PAINEL.CONVERSA.MOTIVO_CAIU',
  session_stopped: 'LIGACAO_NO_PAINEL.CONVERSA.MOTIVO_CAIU',
  media_failed: 'LIGACAO_NO_PAINEL.CONVERSA.MOTIVO_CAIU',
};
const motivoDaSaida = computed(() => {
  if (props.call.provider !== 'waha') return '';
  if (props.call.direction !== VOICE_CALL_DIRECTION.OUTBOUND) return '';
  const chave = MOTIVO_DO_MOTOR[props.call.endReason];
  return chave ? t(chave) : '';
});

// #3606 (P4): a ligação que a agente de IA atendeu não tem pessoa da equipe (`agent`): quem atendeu é ela, com o selo.
// A que ela atendeu e passou para uma pessoa mostra a pessoa, com "Passada pela IA": o filtro "Atendidas pela agente de
// IA" traz as duas, porque a IA atendeu primeiro.
const quemAtendeu = computed(() => {
  if (props.call.agent)
    return {
      ...props.call.agent,
      ia: false,
      passadaPelaIa: Boolean(props.call.agenteIa?.name),
    };
  if (props.call.agenteIa?.name)
    return { name: props.call.agenteIa.name, avatar: '', ia: true };
  return null;
});

const agentActionLabel = computed(() => {
  if (!quemAtendeu.value) return '';
  if (kind.value === CALL_KIND.OUTGOING) return t('CALLS_PAGE.ROW.DIALED_BY');
  // Ligação feita pela caixa WAHA sem resposta: quem ligou e o motivo (#3509).
  if (kind.value === CALL_KIND.NO_REPLY && motivoDaSaida.value) {
    return t('CALLS_PAGE.ROW.DIALED_BY');
  }
  if (kind.value === CALL_KIND.INCOMING) return t('CALLS_PAGE.ROW.PICKED_BY');
  // Ongoing collapses direction, so resolve dialed-vs-picked from the raw value.
  if (kind.value === CALL_KIND.ONGOING) {
    return props.call.direction === VOICE_CALL_DIRECTION.OUTBOUND
      ? t('CALLS_PAGE.ROW.DIALED_BY')
      : t('CALLS_PAGE.ROW.PICKED_BY');
  }
  return '';
});

const resultLabel = computed(() => {
  if (kind.value === CALL_KIND.MISSED)
    return t('LIGACAO_NO_PAINEL.PAGINA.NINGUEM_ATENDEU');
  if (kind.value === CALL_KIND.NO_REPLY) {
    return t('CALLS_PAGE.ROW.NO_CONTACT_ANSWER');
  }
  if (kind.value === CALL_KIND.FAILED)
    return t('LIGACAO_NO_PAINEL.PAGINA.NAO_CONECTOU');
  if (kind.value === CALL_KIND.ONGOING) {
    return props.call.status === VOICE_CALL_STATUS.RINGING
      ? t('CALLS_PAGE.ROW.RINGING')
      : t('CALLS_PAGE.ROW.IN_PROGRESS');
  }
  return t('CALLS_PAGE.ROW.ANSWERED');
});

const providerIcon = computed(() =>
  getInboxVoiceIcon(props.call.inbox.channelType, props.call.inbox.medium)
);

const createdAtLabel = computed(() =>
  quandoFoiALigacao(
    props.call.createdAt,
    t('CALLS_PAGE.ROW.YESTERDAY'),
    locale.value
  )
);

const createdAtTooltip = computed(() => exactTimestamp(props.call.createdAt));

const conversationRoute = computed(() => ({
  name: 'inbox_conversation',
  params: {
    accountId: route.params.accountId,
    conversation_id: props.call.conversation.displayId,
  },
  query: { messageId: props.call.messageId },
}));
</script>

<template>
  <!-- #3508: a borda fica no bloco, para o que vem embaixo da linha (o resumo da ligação) ficar junto dela. -->
  <div class="border-b border-n-weak">
    <div class="flex flex-col gap-2 py-3.5 lg:hidden">
      <div class="flex items-center gap-2 min-w-0">
        <Avatar
          :src="call.contact?.avatar"
          :name="contactName"
          :size="24"
          rounded-full
        />
        <span
          v-tooltip.top="{
            content: contactName,
            delay: { show: 500, hide: 0 },
          }"
          class="text-heading-3 font-medium truncate text-n-slate-12 min-w-0"
        >
          {{ contactName }}
        </span>
        <!-- A hora fica sempre aqui, no mesmo lugar em toda ligação (#3508). -->
        <span
          v-tooltip.top="{
            content: createdAtTooltip,
            delay: { show: 500, hide: 0 },
          }"
          class="ms-auto shrink-0 text-label-small text-n-slate-11 tabular-nums"
        >
          {{ createdAtLabel }}
        </span>
        <CallStatusBadge :kind="kind" class="shrink-0" />
        <RouterLink
          :to="conversationRoute"
          class="inline-flex items-center h-6 gap-1 px-2 text-label-small outline outline-1 -outline-offset-1 rounded-md outline-n-weak text-n-slate-11 hover:bg-n-alpha-1 shrink-0"
        >
          <Icon
            icon="i-lucide-message-circle"
            class="size-3.5 text-n-slate-11"
          />
          {{ call.conversation.displayId }}
          <Icon
            icon="i-lucide-arrow-up-right"
            class="size-3.5 text-n-slate-11"
          />
        </RouterLink>
      </div>
      <!-- No celular a linha quebra em vez de cortar o nome de quem atendeu e o da caixa (#3508). -->
      <div class="flex flex-wrap items-center gap-x-1.5 gap-y-1 min-w-0">
        <template v-if="agentActionLabel">
          <span class="text-label-small text-n-slate-10 shrink-0">
            {{ agentActionLabel }}
          </span>
          <Avatar
            :src="quemAtendeu.avatar"
            :name="quemAtendeu.name"
            :size="20"
            rounded-full
          />
          <span class="text-body-main text-n-slate-12 min-w-0 break-words">
            {{ quemAtendeu.name }}
          </span>
          <span
            v-if="quemAtendeu.ia || quemAtendeu.passadaPelaIa"
            class="inline-flex items-center gap-1 px-1.5 py-0.5 rounded-md text-label-small bg-n-teal-3 text-n-teal-11 shrink-0"
            data-selo-agente-ia
          >
            <Icon icon="i-lucide-sparkles" class="size-3" />
            {{
              quemAtendeu.ia
                ? t('LIGACAO_NO_PAINEL.CONVERSA.SELO_IA')
                : t('LIGACAO_NO_PAINEL.PAGINA.SELO_PASSADA_PELA_IA')
            }}
          </span>
          <span
            v-if="motivoDaSaida"
            class="text-body-main text-n-slate-11 min-w-0 break-words"
          >
            {{
              t('LIGACAO_NO_PAINEL.CONVERSA.MOTIVO_AO_LADO', {
                motivo: motivoDaSaida,
              })
            }}
          </span>
        </template>
        <!-- Sem agente (ou falhou): o resultado e, na ligação feita, o motivo ao lado -->
        <template v-else>
          <span class="text-body-main text-n-slate-10 min-w-0 break-words">
            {{ resultLabel }}
          </span>
          <span
            v-if="motivoDaSaida"
            class="text-body-main text-n-slate-11 min-w-0 break-words"
          >
            {{
              t('LIGACAO_NO_PAINEL.CONVERSA.MOTIVO_AO_LADO', {
                motivo: motivoDaSaida,
              })
            }}
          </span>
        </template>
        <span class="w-px h-3 bg-n-strong shrink-0" />
        <Icon :icon="providerIcon" class="size-4 text-n-slate-11 shrink-0" />
        <span class="text-body-main text-n-slate-11 min-w-0 break-words">
          {{ call.inbox.name }}
        </span>
      </div>
      <div
        v-if="call.recordingUrl"
        class="flex items-center gap-2 min-w-0 justify-between"
      >
        <AudioPlayer
          :src="call.recordingUrl"
          :fallback-duration="call.durationSeconds || 0"
          grande
          class="flex-1 sm:flex-[0.7] min-w-0"
        />
      </div>
    </div>

    <div
      class="hidden items-center gap-x-1.5 gap-y-2.5 lg:flex lg:items-center lg:gap-1.5"
    >
      <div class="flex items-center gap-2.5 min-w-0 w-52 shrink-0 py-3.5">
        <Avatar
          :src="call.contact?.avatar"
          :name="contactName"
          :size="24"
          rounded-full
        />
        <span
          v-tooltip.top="{
            content: contactName,
            delay: { show: 500, hide: 0 },
          }"
          class="text-heading-3 font-medium truncate text-n-slate-12"
        >
          {{ contactName }}
        </span>
      </div>
      <div
        class="flex flex-nowrap items-center gap-x-2 gap-y-2 min-w-0 grow shrink"
      >
        <div class="flex items-center gap-x-2 min-w-0 lg:contents py-3.5">
          <CallStatusBadge :kind="kind" class="shrink-0" />
          <div
            v-if="agentActionLabel"
            class="gap-x-1.5 min-w-0 flex items-center"
          >
            <span
              class="text-label-small text-n-slate-10 truncate shrink min-w-8 xl:min-w-14"
            >
              {{ agentActionLabel }}
            </span>
            <span class="flex items-center gap-1.5 min-w-16 shrink-[20]">
              <Avatar
                :src="quemAtendeu.avatar"
                :name="quemAtendeu.name"
                :size="20"
                rounded-full
              />
              <span
                v-tooltip.top="{
                  content: quemAtendeu.name,
                  delay: { show: 500, hide: 0 },
                }"
                class="text-body-main truncate text-n-slate-12 min-w-0"
              >
                {{ quemAtendeu.name }}
              </span>
            </span>
            <span
              v-if="quemAtendeu.ia || quemAtendeu.passadaPelaIa"
              class="inline-flex items-center gap-1 px-1.5 py-0.5 rounded-md text-label-small bg-n-teal-3 text-n-teal-11 shrink-0"
              data-selo-agente-ia
            >
              <Icon icon="i-lucide-sparkles" class="size-3" />
              {{
                quemAtendeu.ia
                  ? t('LIGACAO_NO_PAINEL.CONVERSA.SELO_IA')
                  : t('LIGACAO_NO_PAINEL.PAGINA.SELO_PASSADA_PELA_IA')
              }}
            </span>
            <span
              v-if="motivoDaSaida"
              class="text-body-main truncate text-n-slate-11 min-w-0"
            >
              {{
                t('LIGACAO_NO_PAINEL.CONVERSA.MOTIVO_AO_LADO', {
                  motivo: motivoDaSaida,
                })
              }}
            </span>
          </div>
          <template v-else-if="resultLabel">
            <span
              class="text-body-main truncate text-n-slate-10 min-w-0 shrink-[20]"
            >
              {{ resultLabel }}
            </span>
            <span
              v-if="motivoDaSaida"
              class="text-body-main truncate text-n-slate-11 min-w-0"
            >
              {{
                t('LIGACAO_NO_PAINEL.CONVERSA.MOTIVO_AO_LADO', {
                  motivo: motivoDaSaida,
                })
              }}
            </span>
          </template>
        </div>
        <AudioPlayer
          v-if="call.recordingUrl"
          :src="call.recordingUrl"
          :fallback-duration="call.durationSeconds || 0"
          grande
          class="w-auto min-w-44 shrink mx-auto"
        />
      </div>
      <div
        v-tooltip.top="{
          content: call.inbox.name,
          delay: { show: 500, hide: 0 },
        }"
        class="flex items-center gap-1 justify-end w-40 min-w-4 shrink-[100] py-3.5"
      >
        <Icon :icon="providerIcon" class="size-4 text-n-slate-11 shrink-0" />
        <span class="text-body-main truncate text-n-slate-11 min-w-0">
          {{ call.inbox.name }}
        </span>
      </div>
      <RouterLink
        :to="conversationRoute"
        class="inline-flex items-center h-6 gap-1 px-2 text-label-small py-3.5 outline outline-1 -outline-offset-1 rounded-md outline-n-weak text-n-slate-11 hover:bg-n-alpha-1 shrink-0 justify-self-start"
      >
        <Icon icon="i-lucide-message-circle" class="size-3.5 text-n-slate-11" />
        {{ call.conversation.displayId }}
        <Icon icon="i-lucide-arrow-up-right" class="size-3.5 text-n-slate-11" />
      </RouterLink>
      <span
        v-tooltip.top="{
          content: createdAtTooltip,
          delay: { show: 500, hide: 0 },
        }"
        class="text-label-small text-end text-n-slate-11 truncate py-3.5 tabular-nums justify-self-end min-w-16 max-w-20 shrink-0"
      >
        {{ createdAtLabel }}
      </span>
    </div>
    <slot />
  </div>
</template>
