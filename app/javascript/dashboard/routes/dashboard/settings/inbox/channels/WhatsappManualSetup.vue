<script setup>
import { computed, inject, nextTick, reactive, ref } from 'vue';
import { I18nT, useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useStore } from 'vuex';
import { useTimeoutPoll } from '@vueuse/core';

import WhatsappChannelAPI from 'dashboard/api/channel/whatsappChannel';
import Banner from 'dashboard/components-next/banner/Banner.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import { useAlert } from 'dashboard/composables';
import { useBranding } from 'shared/composables/useBranding';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import ManualSetupVideo from './whatsapp/ManualSetupVideo.vue';
import AvisoDaJornada from '../canais/conectar/AvisoDaJornada.vue';
import PedirAjudaAEquipe from '../canais/conectar/PedirAjudaAEquipe.vue';
import BotaoDaJornada from '../canais/conectar/BotaoDaJornada.vue';

// #3651 PR 2: dentro da jornada nova do WhatsApp oficial, a moldura já traz o título, o fim leva a "Quem atende" e o
// voltar do primeiro passo vai para onde vai o voltar da moldura (lá não existe mais a lista de provedores).
const props = defineProps({
  semCabecalho: { type: Boolean, default: false },
});
const destinoDoCanalCriado = inject('destinoDoCanalCriado', null);
const voltarDaJornada = inject('voltarDaJornada', null);

const { t, te } = useI18n();
const { replaceInstallationName } = useBranding();
const route = useRoute();
const router = useRouter();
const store = useStore();

const TOTAL_STEPS = 5;
// #3651: dentro da jornada de conectar, os botões têm a altura dos botões da jornada (48 px).
const tamanhoDoBotao = computed(() => (props.semCabecalho ? 'lg' : undefined));
// #3651: dentro da jornada de canais, as palavras da jornada ("canal", "Quem atende"), sem "caixa de entrada", "webhook"
// nem "agentes". O texto que a jornada não reescreve continua o do formulário de sempre.
const tx = (chave, valores) => {
  const daJornada = `CANAIS_DE_ATENDIMENTO.CONECTAR.OFICIAL.MANUAL.${chave}`;
  if (props.semCabecalho && te(daJornada)) return t(daJornada, valores);
  return t(`INBOX_MGMT.ADD.WHATSAPP.MANUAL_SETUP.${chave}`, valores);
};
const classeDoTitulo = computed(() =>
  props.semCabecalho
    ? 'text-2xl font-semibold tracking-tight text-n-slate-12'
    : 'text-heading-2 text-n-slate-12'
);
const POLL_INTERVAL = 2000;
const MAX_POLL_ATTEMPTS = 5;
const META_APPS_URL = 'https://developers.facebook.com/apps/';
const META_BUSINESS_SETTINGS_URL =
  'https://business.facebook.com/settings/system-users/';
const VIDEO_BASE_URL = '/videos/whatsapp/manual-setup';
const VIDEOS = {
  app: {
    src: `${VIDEO_BASE_URL}/create-meta-app.mp4`,
    poster: `${VIDEO_BASE_URL}/create-meta-app-poster.jpg`,
  },
  number: {
    src: `${VIDEO_BASE_URL}/add-phone-number.mp4`,
    poster: `${VIDEO_BASE_URL}/add-phone-number-poster.jpg`,
  },
  token: {
    src: `${VIDEO_BASE_URL}/generate-access-token.mp4`,
    poster: `${VIDEO_BASE_URL}/generate-access-token-poster.jpg`,
  },
};

const currentStep = ref(1);
const isLoading = ref(false);
const errorMessage = ref('');
const inboxId = ref(null);
const showAccessToken = ref(false);
const setupRoot = ref(null);
const pollAttempts = ref(0);

const form = reactive({
  wabaId: '',
  phoneNumberId: '',
  accessToken: '',
  appSecret: '',
  inboxName: '',
});

const preview = ref(null);
const connection = reactive({
  numberAccess: false,
  templateAccess: false,
  callbackConfigured: false,
  callbackUrl: '',
  subscriptionVerified: false,
});

const idsComplete = computed(
  () => form.wabaId.trim() && form.phoneNumberId.trim()
);

// Fork (upgrade 4.20.1, #3120): the app secret (#16548) is optional; the fork never required it to connect a number.
const detailsComplete = computed(
  () => idsComplete.value && form.accessToken.trim()
);

const connectionReady = computed(
  () =>
    connection.numberAccess &&
    connection.templateAccess &&
    connection.callbackConfigured &&
    connection.subscriptionVerified
);

const appInstructions = computed(() => [
  tx('APP.ITEM_2'),
  tx('APP.ITEM_3'),
  tx('APP.ITEM_4'),
]);

const numberInstructions = computed(() => [
  tx('NUMBER.ITEM_1'),
  tx('NUMBER.ITEM_2'),
  tx('NUMBER.ITEM_3'),
  tx('NUMBER.ITEM_4'),
  tx('NUMBER.ITEM_5'),
  tx('NUMBER.ITEM_6'),
]);

const tokenInstructions = computed(() => [
  tx('TOKEN.ITEM_1'),
  tx('TOKEN.ITEM_2'),
  tx('TOKEN.ITEM_3'),
  tx('TOKEN.ITEM_4'),
  tx('TOKEN.ITEM_5'),
  tx('TOKEN.ITEM_6'),
]);

const todasAsLinhas = computed(() => [
  {
    key: 'number',
    label: tx('VERIFY.NUMBER_ACCESS'),
    complete: connection.numberAccess,
  },
  {
    key: 'templates',
    label: tx('VERIFY.TEMPLATE_ACCESS'),
    complete: connection.templateAccess,
  },
  {
    key: 'callback',
    label: tx('VERIFY.CALLBACK'),
    complete: connection.callbackConfigured,
  },
  {
    key: 'subscription',
    label: tx('VERIFY.SUBSCRIPTION'),
    complete: connection.subscriptionVerified,
  },
]);

const statusRows = computed(() => {
  const linhas = todasAsLinhas.value;
  if (!props.semCabecalho) return linhas;
  // Na jornada, "Mensagens que chegam" só fica pronta quando o endereço e a assinatura estão prontos.
  const [numero, modelos, endereco, assinatura] = linhas;
  return [
    numero,
    modelos,
    { ...endereco, complete: endereco.complete && assinatura.complete },
  ];
});
const reviewRows = computed(() => [
  {
    label: tx('REVIEW.BUSINESS_NAME'),
    value: preview.value.verified_name || preview.value.display_phone_number,
  },
  {
    label: tx('REVIEW.PHONE_NUMBER'),
    value: preview.value.display_phone_number,
  },
  {
    label: tx('REVIEW.PHONE_ID'),
    value: preview.value.phone_number_id,
  },
  {
    label: tx('REVIEW.WABA_ID'),
    value: preview.value.waba_id,
  },
]);

const apiErrorMessage = error => {
  const message = error.response?.data?.message || '';
  if (/invalid oauth access token|cannot parse access token/i.test(message)) {
    return tx('ERRORS.INVALID_TOKEN');
  }

  return message || tx('ERRORS.GENERIC');
};

const setStep = step => {
  errorMessage.value = '';
  currentStep.value = step;
  nextTick(() => setupRoot.value?.scrollIntoView({ block: 'start' }));
};

const returnToProviders = () => {
  router.push(
    voltarDaJornada?.value || {
      name: route.name,
      params: route.params,
      query: {},
    }
  );
};

const goBack = () => {
  if (currentStep.value > 1) {
    setStep(currentStep.value - 1);
    return;
  }

  returnToProviders();
};

const continueFromIds = () => {
  if (!idsComplete.value) {
    errorMessage.value = tx('ERRORS.IDS_REQUIRED');
    return;
  }

  setStep(3);
};

const verifyDetails = async () => {
  if (!detailsComplete.value) {
    errorMessage.value = tx('ERRORS.REQUIRED');
    return;
  }

  isLoading.value = true;
  errorMessage.value = '';
  try {
    const { data } = await WhatsappChannelAPI.previewManualSetup({
      waba_id: form.wabaId.trim(),
      phone_number_id: form.phoneNumberId.trim(),
      access_token: form.accessToken.trim(),
    });
    preview.value = data;
    form.inboxName = data.suggested_inbox_name;
    setStep(4);
  } catch (error) {
    errorMessage.value = apiErrorMessage(error);
  } finally {
    isLoading.value = false;
  }
};

const applyWebhookStatus = status => {
  connection.callbackConfigured = Boolean(status.callback_configured);
  connection.callbackUrl = status.callback_url || '';
  connection.subscriptionVerified = Boolean(status.subscription_verified);
};

const copyWebhookUrl = async () => {
  await copyTextToClipboard(connection.callbackUrl);
  useAlert(tx('VERIFY.COPY_SUCCESS'));
};

const refreshWebhookStatus = async ({ showError = true } = {}) => {
  if (!inboxId.value) return;

  try {
    const { data } = await WhatsappChannelAPI.getManualWebhookStatus(
      inboxId.value
    );
    applyWebhookStatus(data);
  } catch (error) {
    if (showError) errorMessage.value = apiErrorMessage(error);
  }
};

const {
  resume: resumePolling,
  pause: pausePolling,
  isActive: conferindo,
} = useTimeoutPoll(
  async () => {
    await refreshWebhookStatus({ showError: false });
    pollAttempts.value += 1;
    if (connectionReady.value || pollAttempts.value >= MAX_POLL_ATTEMPTS) {
      pausePolling();
    }
  },
  POLL_INTERVAL,
  { immediate: false }
);

// #3651: na jornada, a conferência que acabou sem a Meta confirmar o endereço vira um aviso com o que fazer, no lugar
// do erro cru da Meta (que fica em "Ver o que a Meta respondeu") e do "Conferindo…" que não confere mais.
const naoChegam = computed(
  () =>
    props.semCabecalho &&
    currentStep.value === 5 &&
    !connectionReady.value &&
    !conferindo.value &&
    !isLoading.value
);
const verRespostaDaMeta = ref(false);
const tj = chave => t(`CANAIS_DE_ATENDIMENTO.CONECTAR.OFICIAL.MANUAL.${chave}`);
// Na jornada, o título da conferência diz como ela acabou, em vez de ficar em "Conferindo".
const fimDaConferencia = computed(() => {
  if (!props.semCabecalho) return null;
  if (connectionReady.value)
    return {
      titulo: tj('VERIFY.SUCESSO_TITULO'),
      apoio: tj('VERIFY.SUCESSO_APOIO'),
    };
  if (naoChegam.value)
    return {
      titulo: tj('NAO_CHEGAM.TITULO_DA_TELA'),
      apoio: tj('NAO_CHEGAM.APOIO'),
    };
  return null;
});

const startPolling = () => {
  pollAttempts.value = 0;
  resumePolling();
};

const connectNumber = async () => {
  isLoading.value = true;
  errorMessage.value = '';
  try {
    const { data } = await WhatsappChannelAPI.connectManualSetup({
      waba_id: form.wabaId.trim(),
      phone_number_id: form.phoneNumberId.trim(),
      access_token: form.accessToken.trim(),
      app_secret: form.appSecret.trim(),
      inbox_name: form.inboxName.trim(),
    });
    inboxId.value = data.id;
    connection.numberAccess = Boolean(data.number_access);
    connection.templateAccess = Boolean(data.template_access);
    if (data.webhook_error) errorMessage.value = data.webhook_error;
    currentStep.value = 5;
    startPolling();
  } catch (error) {
    errorMessage.value = apiErrorMessage(error);
  } finally {
    isLoading.value = false;
  }
};

const retryWebhookSetup = async () => {
  isLoading.value = true;
  errorMessage.value = '';
  try {
    const { data } = await WhatsappChannelAPI.setupManualWebhook(inboxId.value);
    applyWebhookStatus(data);
    if (!connectionReady.value) startPolling();
  } catch (error) {
    errorMessage.value = apiErrorMessage(error);
  } finally {
    isLoading.value = false;
  }
};

const continueToAgents = async () => {
  await store.dispatch('inboxes/get');
  router.replace(
    destinoDoCanalCriado
      ? destinoDoCanalCriado(inboxId.value)
      : {
          name: 'settings_inboxes_add_agents',
          params: { page: 'new', inbox_id: inboxId.value },
        }
  );
};
</script>

<template>
  <div
    ref="setupRoot"
    class="mx-auto flex w-full max-w-6xl flex-col gap-4 py-2"
  >
    <div v-if="!semCabecalho" class="px-1">
      <div class="min-w-0 flex-1">
        <h1 class="text-heading-1 text-n-slate-12">
          {{ tx('HEADER.TITLE') }}
        </h1>
        <p class="mt-1 text-body-main text-n-slate-11">
          {{ replaceInstallationName(tx('HEADER.DESCRIPTION')) }}
        </p>
      </div>
    </div>

    <div
      :class="
        semCabecalho
          ? 'rounded-3xl bg-n-solid-1 p-5 shadow-sm ring-1 ring-inset ring-n-weak sm:p-8'
          : 'rounded-2xl border border-n-weak bg-n-surface-2 p-5'
      "
    >
      <p
        v-if="semCabecalho"
        data-parte
        class="m-0 text-sm font-semibold text-n-slate-11"
      >
        {{
          t('CANAIS_DE_ATENDIMENTO.CONECTAR.OFICIAL.META_PARTE', {
            atual: currentStep,
            total: TOTAL_STEPS,
          })
        }}
      </p>
      <div v-else class="flex justify-end">
        <div class="grid w-40 grid-cols-5 gap-1.5">
          <div
            v-for="step in TOTAL_STEPS"
            :key="step"
            class="h-1.5 rounded-full"
            :class="step <= currentStep ? 'bg-n-brand' : 'bg-n-slate-3'"
          />
        </div>
      </div>

      <Banner
        v-if="errorMessage && currentStep !== 3 && !naoChegam"
        color="ruby"
        class="mt-6"
      >
        {{ errorMessage }}
      </Banner>

      <section v-if="currentStep === 1" class="mt-3 grid gap-5 lg:grid-cols-2">
        <div class="lg:col-span-2">
          <h2 :class="classeDoTitulo">
            {{ tx('APP.TITLE') }}
          </h2>
          <p class="mt-2 max-w-3xl text-body-main text-n-slate-11">
            {{ tx('APP.DESCRIPTION') }}
          </p>
        </div>

        <ol
          class="ms-5 list-decimal space-y-3 text-body-main text-n-slate-11 marker:font-medium marker:text-n-slate-12"
        >
          <li class="ps-2">
            <I18nT
              keypath="INBOX_MGMT.ADD.WHATSAPP.MANUAL_SETUP.APP.ITEM_1"
              tag="span"
            >
              <template #metaDevelopers>
                <a
                  :href="META_APPS_URL"
                  target="_blank"
                  rel="noopener noreferrer"
                  class="font-medium text-n-brand hover:underline"
                >
                  {{ tx('APP.META_DEVELOPERS') }}
                </a>
              </template>
            </I18nT>
          </li>
          <li
            v-for="instruction in appInstructions"
            :key="instruction"
            class="ps-2"
          >
            {{ instruction }}
          </li>
        </ol>

        <ManualSetupVideo
          v-bind="VIDEOS.app"
          class="self-start"
          :title="tx('APP.VIDEO_TITLE')"
          :description="tx('APP.VIDEO_DESCRIPTION')"
        />

        <div
          class="flex items-center justify-between border-t border-n-weak pt-5 lg:col-span-2"
        >
          <Button
            v-if="!semCabecalho"
            :size="tamanhoDoBotao"
            :label="tx('ACTIONS.BACK')"
            variant="outline"
            color="slate"
            @click="goBack"
          />
          <Button
            :size="tamanhoDoBotao"
            class="ms-auto"
            :label="tx('ACTIONS.APP_READY')"
            trailing-icon
            icon="i-lucide-arrow-right"
            @click="setStep(2)"
          />
        </div>
      </section>

      <section
        v-else-if="currentStep === 2"
        class="mt-3 grid gap-5 lg:grid-cols-2"
      >
        <div class="lg:col-span-2">
          <h2 :class="classeDoTitulo">
            {{ tx('NUMBER.TITLE') }}
          </h2>
          <p class="mt-2 max-w-3xl text-body-main text-n-slate-11">
            {{ tx('NUMBER.DESCRIPTION') }}
          </p>
        </div>

        <ol
          class="ms-5 list-decimal space-y-3 text-body-main text-n-slate-11 marker:font-medium marker:text-n-slate-12"
        >
          <li
            v-for="instruction in numberInstructions"
            :key="instruction"
            class="ps-2"
          >
            {{ instruction }}
          </li>
        </ol>

        <div class="flex min-w-0 flex-col gap-4">
          <ManualSetupVideo
            v-bind="VIDEOS.number"
            :title="tx('NUMBER.VIDEO_TITLE')"
            :description="tx('NUMBER.VIDEO_DESCRIPTION')"
          />

          <a
            :href="META_APPS_URL"
            target="_blank"
            rel="noopener noreferrer"
            class="inline-flex w-fit items-center gap-2 text-sm font-medium text-n-brand hover:underline"
          >
            {{ tx('ACTIONS.OPEN_META_APPS') }}
            <Icon icon="i-lucide-external-link" />
          </a>
        </div>

        <div
          class="grid gap-5 rounded-xl border border-n-weak p-5 lg:col-span-2 lg:grid-cols-2"
        >
          <Input
            v-model="form.phoneNumberId"
            :label="tx('DETAILS.PHONE_ID_LABEL')"
            :placeholder="tx('DETAILS.PHONE_ID_PLACEHOLDER')"
            :message-type="
              errorMessage && !form.phoneNumberId.trim() ? 'error' : 'info'
            "
            @update:model-value="errorMessage = ''"
          />
          <Input
            v-model="form.wabaId"
            :label="tx('DETAILS.WABA_LABEL')"
            :placeholder="tx('DETAILS.WABA_PLACEHOLDER')"
            :message-type="
              errorMessage && !form.wabaId.trim() ? 'error' : 'info'
            "
            @update:model-value="errorMessage = ''"
          />
        </div>

        <div
          class="flex items-center justify-between border-t border-n-weak pt-5 lg:col-span-2"
        >
          <Button
            :size="tamanhoDoBotao"
            :label="tx('ACTIONS.BACK')"
            variant="outline"
            color="slate"
            @click="goBack"
          />
          <Button
            :size="tamanhoDoBotao"
            :label="tx('ACTIONS.NEXT')"
            trailing-icon
            icon="i-lucide-arrow-right"
            @click="continueFromIds"
          />
        </div>
      </section>

      <section
        v-else-if="currentStep === 3"
        class="mt-3 grid gap-5 lg:grid-cols-2"
      >
        <div class="lg:col-span-2">
          <h2 :class="classeDoTitulo">
            {{ tx('TOKEN.TITLE') }}
          </h2>
          <p class="mt-2 max-w-3xl text-body-main text-n-slate-11">
            {{ tx('TOKEN.DESCRIPTION') }}
          </p>
        </div>

        <ol
          class="ms-5 list-decimal space-y-3 text-body-main text-n-slate-11 marker:font-medium marker:text-n-slate-12"
        >
          <li
            v-for="instruction in tokenInstructions"
            :key="instruction"
            class="ps-2"
          >
            {{ instruction }}
          </li>
        </ol>

        <div class="flex min-w-0 flex-col gap-4">
          <ManualSetupVideo
            v-bind="VIDEOS.token"
            :title="tx('TOKEN.VIDEO_TITLE')"
            :description="tx('TOKEN.VIDEO_DESCRIPTION')"
          />

          <a
            :href="META_BUSINESS_SETTINGS_URL"
            target="_blank"
            rel="noopener noreferrer"
            class="inline-flex w-fit items-center gap-2 text-sm font-medium text-n-brand hover:underline"
          >
            {{ tx('ACTIONS.OPEN_BUSINESS_SETTINGS') }}
            <Icon icon="i-lucide-external-link" />
          </a>
        </div>

        <div class="rounded-xl border border-n-weak p-5 lg:col-span-2">
          <div class="grid items-start gap-3 sm:grid-cols-[1fr_auto]">
            <Input
              v-model="form.accessToken"
              :type="showAccessToken ? 'text' : 'password'"
              autocomplete="off"
              :label="tx('DETAILS.TOKEN_LABEL')"
              :placeholder="tx('DETAILS.TOKEN_PLACEHOLDER')"
              :message="errorMessage"
              :message-type="errorMessage ? 'error' : 'info'"
              @update:model-value="errorMessage = ''"
            />
            <Button
              :label="
                showAccessToken
                  ? tx('ACTIONS.HIDE_TOKEN')
                  : tx('ACTIONS.SHOW_TOKEN')
              "
              variant="outline"
              color="slate"
              class="sm:mt-7"
              @click="showAccessToken = !showAccessToken"
            />
          </div>
          <p
            v-if="!errorMessage"
            class="mt-3 flex items-start gap-2 text-sm text-n-amber-11"
          >
            <Icon icon="i-lucide-triangle-alert" class="mt-0.5 shrink-0" />
            {{ tx('TOKEN.WARNING') }}
          </p>
          <Input
            v-model="form.appSecret"
            type="password"
            autocomplete="off"
            class="mt-5"
            :label="tx('DETAILS.APP_SECRET_LABEL')"
            :placeholder="tx('DETAILS.APP_SECRET_PLACEHOLDER')"
            :message="tx('DETAILS.APP_SECRET_HELP')"
            @update:model-value="errorMessage = ''"
          />
        </div>

        <div
          class="flex items-center justify-between border-t border-n-weak pt-5 lg:col-span-2"
        >
          <Button
            :size="tamanhoDoBotao"
            :label="tx('ACTIONS.BACK')"
            variant="outline"
            color="slate"
            @click="goBack"
          />
          <Button
            :size="tamanhoDoBotao"
            :label="tx('ACTIONS.VERIFY_DETAILS')"
            :is-loading="isLoading"
            :disabled="isLoading"
            @click="verifyDetails"
          />
        </div>
      </section>

      <section v-else-if="currentStep === 4" class="mt-3 flex flex-col gap-5">
        <div>
          <h2 :class="classeDoTitulo">
            {{ tx('REVIEW.TITLE') }}
          </h2>
          <p class="mt-2 max-w-3xl text-body-main text-n-slate-11">
            {{ tx('REVIEW.DESCRIPTION') }}
          </p>
        </div>

        <Banner color="teal">
          <div class="flex items-center gap-2 font-medium">
            <Icon icon="i-lucide-badge-check" />
            {{ tx('REVIEW.VERIFIED') }}
          </div>
        </Banner>

        <dl class="divide-y divide-n-weak rounded-xl border border-n-weak px-5">
          <div
            v-for="row in reviewRows"
            :key="row.label"
            class="grid grid-cols-2 gap-4 py-4"
          >
            <dt class="text-sm text-n-slate-11">{{ row.label }}</dt>
            <dd class="text-sm font-medium text-n-slate-12">{{ row.value }}</dd>
          </div>
        </dl>

        <Input
          v-model="form.inboxName"
          :label="tx('REVIEW.INBOX_NAME')"
          :message="tx('REVIEW.INBOX_NAME_HELP')"
        />

        <div
          class="flex items-center justify-between border-t border-n-weak pt-5"
        >
          <Button
            :size="tamanhoDoBotao"
            :label="tx('ACTIONS.BACK')"
            variant="outline"
            color="slate"
            @click="goBack"
          />
          <Button
            :size="tamanhoDoBotao"
            :label="tx('ACTIONS.CONNECT')"
            :is-loading="isLoading"
            :disabled="isLoading || !form.inboxName.trim()"
            @click="connectNumber"
          />
        </div>
      </section>

      <section v-else class="mt-3 flex flex-col gap-5">
        <div>
          <h2 :class="classeDoTitulo" data-titulo-da-conferencia>
            {{ fimDaConferencia?.titulo || tx('VERIFY.TITLE') }}
          </h2>
          <p class="mt-2 max-w-3xl text-body-main text-n-slate-11">
            {{
              fimDaConferencia?.apoio ||
              replaceInstallationName(tx('VERIFY.DESCRIPTION'))
            }}
          </p>
        </div>

        <!-- Na jornada o endereço não aparece: o sistema registra sozinho e ninguém precisa colar. Ele vai no e-mail
             do suporte, quando é ele que falta. -->
        <div
          v-if="connection.callbackUrl && !semCabecalho"
          class="rounded-xl border border-n-weak p-5"
        >
          <p class="text-sm font-medium text-n-slate-12">
            {{ tx('VERIFY.WEBHOOK_URL') }}
          </p>
          <div class="mt-3 flex items-center gap-3">
            <code
              class="min-w-0 flex-1 break-all rounded-lg bg-n-alpha-1 px-3 py-2.5 text-sm text-n-slate-12"
            >
              {{ connection.callbackUrl }}
            </code>
            <Button
              :size="tamanhoDoBotao"
              :label="tx('VERIFY.COPY')"
              icon="i-lucide-copy"
              variant="outline"
              color="slate"
              @click="copyWebhookUrl"
            />
          </div>
        </div>

        <div
          class="flex flex-col divide-y divide-n-weak rounded-xl border border-n-weak px-5"
        >
          <div
            v-for="status in statusRows"
            :key="status.key"
            class="flex items-center justify-between py-4"
          >
            <span class="text-sm font-medium text-n-slate-12">
              {{ status.label }}
            </span>
            <span
              class="flex items-center gap-2 text-sm"
              :class="status.complete ? 'text-n-teal-11' : 'text-n-amber-11'"
            >
              <Icon
                :icon="
                  status.complete
                    ? 'i-lucide-check-circle'
                    : naoChegam
                      ? 'i-lucide-circle-alert'
                      : 'i-lucide-clock-3'
                "
              />
              {{
                status.complete
                  ? tx('VERIFY.COMPLETE')
                  : naoChegam
                    ? tj('VERIFY.MISSING')
                    : tx('VERIFY.PENDING')
              }}
            </span>
          </div>
        </div>

        <Banner v-if="connectionReady && !semCabecalho" color="teal">
          {{ tx('VERIFY.SUCCESS') }}
        </Banner>

        <AvisoDaJornada
          v-if="naoChegam"
          data-nao-chegam
          alerta
          :titulo="tj('NAO_CHEGAM.TITULO')"
          :texto="tj('NAO_CHEGAM.TEXTO')"
        >
          <template #acoes>
            <PedirAjudaAEquipe
              motivo="META_ENDERECO"
              oficial
              :numero="preview?.display_phone_number || ''"
              :endereco-das-mensagens="connection.callbackUrl"
            />
          </template>
          <template v-if="errorMessage" #rodape>
            <button
              type="button"
              data-ver-resposta-da-meta
              class="inline-flex items-center self-start gap-1.5 px-1 text-base font-semibold underline rounded-lg min-h-11 text-n-blue-11 underline-offset-4 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
              :aria-expanded="verRespostaDaMeta"
              @click="verRespostaDaMeta = !verRespostaDaMeta"
            >
              {{ tj('NAO_CHEGAM.VER_RESPOSTA') }}
              <span
                class="size-4"
                :class="
                  verRespostaDaMeta
                    ? 'i-lucide-chevron-up'
                    : 'i-lucide-chevron-down'
                "
                aria-hidden="true"
              />
            </button>
            <p
              v-if="verRespostaDaMeta"
              data-resposta-da-meta
              class="p-3 m-0 text-sm break-words rounded-xl bg-n-solid-1 text-n-slate-12 ring-1 ring-inset ring-n-weak"
            >
              {{ errorMessage }}
            </p>
          </template>
        </AvisoDaJornada>

        <!-- Na jornada, os botões da jornada, o principal primeiro: conferir de novo quando a Meta não confirmou, e
             continuar quando deu certo. -->
        <div
          v-if="semCabecalho"
          data-rodape-da-conferencia
          class="flex flex-col gap-3 border-t border-n-weak pt-5 sm:flex-row"
        >
          <BotaoDaJornada
            v-if="!naoChegam"
            data-continuar
            seta
            :carregando="isLoading"
            :rotulo="tx('ACTIONS.CONTINUE')"
            @click="continueToAgents"
          />
          <BotaoDaJornada
            data-conferir-de-novo
            icone="i-lucide-refresh-cw"
            :secundario="!naoChegam"
            :carregando="isLoading"
            :rotulo="tx('ACTIONS.RETRY_WEBHOOK')"
            @click="retryWebhookSetup"
          />
          <BotaoDaJornada
            v-if="naoChegam"
            data-continuar
            seta
            secundario
            :carregando="isLoading"
            :rotulo="tj('NAO_CHEGAM.CONTINUAR')"
            @click="continueToAgents"
          />
        </div>
        <div
          v-else
          class="flex items-center justify-between border-t border-n-weak pt-5"
        >
          <Button
            :label="tx('ACTIONS.RETRY_WEBHOOK')"
            variant="outline"
            color="slate"
            :is-loading="isLoading"
            :disabled="isLoading"
            @click="retryWebhookSetup"
          />
          <Button
            :label="tx('ACTIONS.CONTINUE')"
            trailing-icon
            icon="i-lucide-arrow-right"
            :disabled="isLoading"
            @click="continueToAgents"
          />
        </div>
      </section>
    </div>
  </div>
</template>
