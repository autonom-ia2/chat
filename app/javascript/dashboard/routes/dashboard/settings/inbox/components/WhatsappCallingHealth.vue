<script setup>
// Upgrade 4.20.3 (#3617), desenho do fork: primeiro uma frase que responde "as ligações funcionam?" e, quando falta
// algo, um passo só (ativar, voltar a receber, pedir ajuda ou conferir de novo). As três conferências da Meta ficam
// em "Ver detalhes". Sem resposta da Meta, a tela confere de novo sozinha.
import {
  computed,
  onActivated,
  onBeforeUnmount,
  onDeactivated,
  ref,
  watch,
} from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute } from 'vue-router';
import { useMapGetter } from 'dashboard/composables/store';
import { useLocale } from 'shared/composables/useLocale';

import ButtonV4 from 'next/button/Button.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import PedirAjudaPorEmail from './PedirAjudaPorEmail.vue';

const props = defineProps({
  calling: {
    type: Object,
    required: true,
  },
  isEnablingCalling: {
    type: Boolean,
    default: false,
  },
  isRegisteringWebhook: {
    type: Boolean,
    default: false,
  },
  // A Meta recusou o "Ativar as ligações": só a nossa equipe resolve.
  enableRefused: {
    type: Boolean,
    default: false,
  },
  phoneNumber: {
    type: String,
    default: '',
  },
  // O servidor vai pedir as ligações de novo sozinho nesta hora: nada a fazer até lá.
  enableRetryAt: {
    type: String,
    default: '',
  },
});

const emit = defineEmits(['enableCalling', 'registerWebhook', 'refresh']);

const { t } = useI18n();
const { resolvedLocale } = useLocale();
const route = useRoute();
const getInbox = useMapGetter('inboxes/getInbox');

const PREFIX = 'INBOX_MGMT.ACCOUNT_HEALTH.CALLING';
const HEALTHY_STATUSES = ['enabled', 'configured', 'eligible'];
// Sem resposta da Meta, confere de novo a cada minuto, até cinco vezes.
const RECHECK_MS = 60000;
const MAX_RECHECKS = 5;

const caixa = computed(() => {
  const inbox = getInbox.value?.(Number(route?.params?.inboxId));
  return inbox?.id ? { id: inbox.id, name: inbox.name } : null;
});

// "sábado, 19/12, às 18:36": o dia e a hora em partes, para a frase ler como fala.
const formatDate = value => {
  const date = new Date(value);
  return t(`${PREFIX}.DATE_AT`, {
    day: new Intl.DateTimeFormat(resolvedLocale.value, {
      weekday: 'long',
      day: '2-digit',
      month: '2-digit',
    }).format(date),
    time: new Intl.DateTimeFormat(resolvedLocale.value, {
      hour: '2-digit',
      minute: '2-digit',
    }).format(date),
  });
};

const metaStatus = computed(() => props.calling.meta_status || {});
const webhook = computed(() => props.calling.webhook_subscription || {});
const eligibility = computed(() => props.calling.eligibility || {});
const statuses = computed(() => [
  metaStatus.value.status,
  webhook.value.status,
  eligibility.value.status,
]);

// Depois das tentativas sozinha, a tela não promete mais conferir: oferece conferir agora e pedir ajuda.
const gaveUp = ref(false);

const pauseEnd = computed(() => {
  const dates = (eligibility.value.restrictions || [])
    .map(({ expires_at: expiresAt }) => expiresAt)
    .filter(Boolean)
    .sort();
  return dates.length ? formatDate(dates[dates.length - 1]) : '';
});

// A frase do topo e o passo que sobra para a pessoa, do mais grave para o mais leve.
const summary = computed(() => {
  // A recusa guardada só vale enquanto as ligações seguem desligadas (ligadas pela Meta, o pedido antigo não importa).
  if (props.enableRefused && metaStatus.value.status !== 'enabled') {
    return { key: 'REFUSED', action: 'help', caso: 'ligacoes_recusa' };
  }
  if (props.enableRetryAt && metaStatus.value.status !== 'enabled') {
    return {
      key: 'RETRYING',
      params: {
        time: new Intl.DateTimeFormat(resolvedLocale.value, {
          hour: '2-digit',
          minute: '2-digit',
        }).format(new Date(props.enableRetryAt)),
      },
    };
  }
  if (statuses.value.every(status => status === 'unverified')) {
    return gaveUp.value
      ? { key: 'NO_ANSWER_GAVE_UP', action: 'refresh', help: true }
      : { key: 'NO_ANSWER', action: 'refresh' };
  }
  if (metaStatus.value.status === 'disabled') {
    return { key: 'DISABLED', action: 'enable' };
  }
  if (eligibility.value.status === 'restricted') {
    return {
      key: pauseEnd.value ? 'PAUSED' : 'PAUSED_NO_DATE',
      params: { date: pauseEnd.value },
    };
  }
  if (webhook.value.reason === 'app_not_subscribed') {
    return { key: 'NOT_ARRIVING', action: 'register' };
  }
  if (webhook.value.reason === 'calls_field_missing') {
    return { key: 'NEEDS_OUR_TEAM', action: 'help' };
  }
  if (statuses.value.includes('unverified')) {
    return gaveUp.value
      ? { key: 'NO_ANSWER_GAVE_UP', action: 'refresh', help: true }
      : { key: 'PARTIAL', action: 'refresh' };
  }
  return { key: 'OK' };
});

const isHealthy = computed(() => summary.value.key === 'OK');

const checks = computed(() =>
  [
    {
      key: 'metaStatus',
      label: t(`${PREFIX}.META_STATUS.LABEL`),
      status: metaStatus.value.status,
      hints:
        metaStatus.value.status === 'disabled'
          ? [t(`${PREFIX}.META_STATUS.DISABLED_HINT`)]
          : [],
    },
    {
      key: 'webhookSubscription',
      label: t(`${PREFIX}.WEBHOOK_SUBSCRIPTION.LABEL`),
      status: webhook.value.status,
      hints: webhook.value.reason
        ? [
            t(
              `${PREFIX}.WEBHOOK_SUBSCRIPTION.${webhook.value.reason.toUpperCase()}`
            ),
          ]
        : [],
    },
    {
      key: 'eligibility',
      label: t(`${PREFIX}.ELIGIBILITY.LABEL`),
      status: eligibility.value.status,
      hints: (eligibility.value.restrictions || []).map(
        ({ type, expires_at: expiresAt }) =>
          t(`${PREFIX}.ELIGIBILITY.${type}`, {
            date: expiresAt ? formatDate(expiresAt) : '',
          })
      ),
    },
  ].map(check => ({
    ...check,
    isHealthy: HEALTHY_STATUSES.includes(check.status),
    statusLabel: t(`${PREFIX}.STATUSES.${check.status.toUpperCase()}`),
    hints:
      check.status === 'unverified'
        ? [t(`${PREFIX}.UNVERIFIED_HINT`)]
        : check.hints,
  }))
);

const showDetails = ref(false);

let recheckTimer = null;
let rechecks = 0;

// "Conferir agora" fica girando até a resposta nova chegar (ou desiste em 15 s, se a conferência falhar).
const checking = ref(false);
let checkingTimer = null;
const checkNow = () => {
  checking.value = true;
  rechecks = 0;
  gaveUp.value = false;
  // A conferência manual toma o lugar da automática que estava marcada.
  clearTimeout(recheckTimer);
  clearTimeout(checkingTimer);
  checkingTimer = setTimeout(() => {
    checking.value = false;
  }, 15000);
  emit('refresh');
};

// A página de configurações fica em cache (KeepAlive): só a visível confere sozinha.
let isActive = true;
const scheduleRecheck = () => {
  clearTimeout(recheckTimer);
  if (!isActive) return;
  if (!statuses.value.includes('unverified')) {
    rechecks = 0;
    gaveUp.value = false;
    return;
  }
  if (rechecks >= MAX_RECHECKS) {
    gaveUp.value = true;
    return;
  }
  recheckTimer = setTimeout(() => {
    rechecks += 1;
    emit('refresh');
  }, RECHECK_MS);
};

watch(
  () => props.calling,
  () => {
    checking.value = false;
    clearTimeout(checkingTimer);
    scheduleRecheck();
  },
  { immediate: true }
);

onDeactivated(() => {
  isActive = false;
  clearTimeout(recheckTimer);
});
onActivated(() => {
  isActive = true;
  scheduleRecheck();
});

onBeforeUnmount(() => {
  clearTimeout(recheckTimer);
  clearTimeout(checkingTimer);
});
</script>

<template>
  <section data-saude-ligacoes>
    <h3 class="text-heading-4 text-n-slate-12">
      {{ t(`${PREFIX}.TITLE`) }}
    </h3>
    <div
      class="flex flex-col gap-3 p-4 mt-3 rounded-lg border bg-n-solid-1"
      :class="isHealthy ? 'border-n-weak' : 'border-n-amber-7'"
      data-resumo
    >
      <div class="flex items-start gap-2">
        <Icon
          :icon="
            isHealthy ? 'i-lucide-check-circle' : 'i-lucide-alert-triangle'
          "
          class="flex-shrink-0 mt-0.5 size-5"
          :class="isHealthy ? 'text-n-teal-11' : 'text-n-amber-11'"
        />
        <p class="mb-0 text-body-main text-n-slate-12" aria-live="polite">
          {{ t(`${PREFIX}.SUMMARY.${summary.key}`, summary.params || {}) }}
        </p>
      </div>
      <div v-if="summary.action" class="flex flex-wrap gap-2 ltr:pl-7 rtl:pr-7">
        <ButtonV4
          v-if="summary.action === 'enable'"
          class="min-h-11"
          :label="t(`${PREFIX}.META_STATUS.FIX_BUTTON`)"
          :is-loading="isEnablingCalling"
          :disabled="isEnablingCalling"
          @click="emit('enableCalling')"
        />
        <ButtonV4
          v-else-if="summary.action === 'register'"
          class="min-h-11"
          :label="t(`${PREFIX}.WEBHOOK_SUBSCRIPTION.REGISTER_BUTTON`)"
          :is-loading="isRegisteringWebhook"
          :disabled="isRegisteringWebhook"
          @click="emit('registerWebhook')"
        />
        <ButtonV4
          v-else-if="summary.action === 'refresh'"
          class="min-h-11"
          color="slate"
          variant="outline"
          icon="i-lucide-refresh-cw"
          :label="t(`${PREFIX}.CHECK_NOW`)"
          :is-loading="checking"
          :disabled="checking"
          @click="checkNow"
        />
        <PedirAjudaPorEmail
          v-if="summary.action === 'help' || summary.help"
          :caso="summary.caso || 'ligacoes'"
          :numero="phoneNumber"
          :caixa="caixa"
          :label="t(`${PREFIX}.ASK_FOR_HELP`)"
          principal
        />
      </div>
    </div>

    <button
      type="button"
      class="inline-flex items-center gap-1 mt-2 min-h-11 text-body-main text-n-blue-11"
      :aria-expanded="showDetails ? 'true' : 'false'"
      data-ver-detalhes
      @click="showDetails = !showDetails"
    >
      {{ t(`${PREFIX}.${showDetails ? 'HIDE_DETAILS' : 'SHOW_DETAILS'}`) }}
      <Icon
        :icon="showDetails ? 'i-lucide-chevron-up' : 'i-lucide-chevron-down'"
        class="size-4"
      />
    </button>

    <div
      v-if="showDetails"
      class="grid grid-cols-1 gap-4 mt-2 xs:grid-cols-2"
      data-detalhes
    >
      <div
        v-for="check in checks"
        :key="check.key"
        class="flex flex-col gap-2 p-4 rounded-lg border border-n-weak bg-n-solid-1"
        :class="{ 'xs:col-span-2': check.hints.length }"
      >
        <span class="text-body-main font-medium text-n-slate-11">
          {{ check.label }}
        </span>
        <span
          class="inline-flex self-start items-center gap-1.5 px-2 py-0.5 min-h-6 text-label-small rounded-md bg-n-alpha-2"
          :class="check.isHealthy ? 'text-n-teal-11' : 'text-n-amber-11'"
        >
          <Icon
            :icon="
              check.isHealthy
                ? 'i-lucide-check-circle'
                : 'i-lucide-alert-triangle'
            "
            class="w-3.5 h-3.5"
          />
          {{ check.statusLabel }}
        </span>
        <p
          v-for="hint in check.hints"
          :key="hint"
          class="max-w-3xl mb-0 text-body-main text-n-slate-11"
        >
          {{ hint }}
        </p>
      </div>
    </div>
  </section>
</template>
