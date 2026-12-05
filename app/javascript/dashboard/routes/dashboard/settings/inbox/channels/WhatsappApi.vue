<script setup>
import { ref, computed, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter, useRoute } from 'vue-router';
import { useStore } from 'dashboard/composables/store';
import { useAlert } from 'dashboard/composables';
import { useVuelidate } from '@vuelidate/core';
import { required } from '@vuelidate/validators';
import WahaInboxAPI from 'dashboard/api/wahaInbox';
import PageHeader from '../../SettingsSubPageHeader.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';
import CampoDeTelefone from 'dashboard/components-next/conversa-canal/mais/CampoDeTelefone.vue';

const { t } = useI18n();
const router = useRouter();
const route = useRoute();
const store = useStore();

// eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
const tk = key => t(`INBOX_MGMT.ADD.WHATSAPP_API.${key}`);

const isAiAgent = ref(false);
const channelName = ref('');
// #3407: celular ou fixo, do Brasil ou de outro país (o campo padrão do painel). Vazio enquanto o número não é válido no país
// escolhido; quem confere de novo é o servidor, com a mesma biblioteca de telefone.
const phone = ref('');
const triedToCreate = ref(false);
const isCreating = ref(false);

const rules = computed(() => ({
  channelName: isAiAgent.value ? {} : { required },
}));
const v$ = useVuelidate(rules, { channelName });
// #3407 frente D: o número já está em uso. Em vez de um aviso que some, a tela diz onde ele está e o próximo passo.
// `this_account`: já tem caixa nesta conta (`existingInbox`). `other_account`: numa caixa de outra conta. `outside`: fora deste painel.
const inUse = ref('');
const existingInbox = ref(null);
const IN_USE = {
  phone_in_another_account: 'other_account',
  phone_in_use_outside: 'outside',
};
watch(phone, () => {
  inUse.value = '';
  existingInbox.value = null;
});
const openHelpCenter = () =>
  router.push({
    name: 'central_de_ajuda',
    params: { accountId: route.params.accountId },
  });
// #3407 frente D: o sistema avisa a nossa equipe por e-mail, com o número e o caso. `sending`, `sent` ou `failed` (a pessoa toca de
// novo). Sem o endereço da equipe nesta instalação, abre a Central de Ajuda.
const helpState = ref('');
const helpFailures = ref(0);
// A resposta da equipe vai para o e-mail de quem pediu: a tela diz qual é.
const myEmail = computed(() => store.getters?.getCurrentUser?.email || '');
// Outro número, ou outro caso: o aviso anterior não vale para ele.
watch(inUse, () => {
  helpState.value = '';
  helpFailures.value = 0;
});
const askForHelp = async () => {
  if (helpState.value === 'sending') return;
  helpState.value = 'sending';
  try {
    const { data } = await WahaInboxAPI.creationHelp({
      phone: phone.value,
      reason: inUse.value,
    });
    // Sem o endereço da equipe, ou com o limite de avisos da conta: a Central de Ajuda é o caminho.
    if (!['sent', 'already_sent'].includes(data.status)) {
      helpState.value = '';
      openHelpCenter();
      return;
    }
    helpState.value = 'sent';
  } catch (error) {
    // O motor não confirma o caso (422): tentar de novo não resolve. Falhou duas vezes: o envio de e-mail pode estar fora. Nos
    // dois, a Central de Ajuda é o caminho que sobra.
    if (error?.response?.status === 422) {
      helpState.value = '';
      openHelpCenter();
      return;
    }
    helpFailures.value += 1;
    helpState.value = 'failed';
    if (helpFailures.value >= 2) openHelpCenter();
  }
};
// O campo do número volta a ser o foco: a pessoa troca o número ali mesmo.
const useAnotherNumber = () => {
  inUse.value = '';
  document
    .querySelector(
      '[data-numero-do-telefone] input, input[data-numero-do-telefone]'
    )
    ?.focus();
};
const openExisting = () =>
  router.push({
    name: 'settings_inbox_show',
    params: { inboxId: existingInbox.value.id, tab: 'connection' },
  });

const phoneError = computed(() =>
  triedToCreate.value && !phone.value ? tk('PHONE.ERROR') : ''
);

const errorMessageFor = code => {
  const known = {
    invalid_phone: 'INVALID_PHONE',
    integration_not_configured: 'NOT_CONFIGURED',
    account_token_missing: 'NOT_CONFIGURED',
    engine_unavailable: 'ENGINE_UNAVAILABLE',
  };
  const key = known[code];
  return key ? tk(`ERROR.${key}`) : tk('ERROR.GENERIC');
};

const createChannel = async () => {
  if (isCreating.value) return;
  triedToCreate.value = true;
  v$.value.$touch();
  if (v$.value.$invalid || !phone.value) return;

  isCreating.value = true;
  try {
    const { data } = await WahaInboxAPI.create({
      phone: phone.value,
      name: isAiAgent.value ? phone.value : channelName.value.trim(),
      aiAgent: isAiAgent.value,
    });
    await store.dispatch('inboxes/get');
    if (data.existing) {
      existingInbox.value = { id: data.id, name: data.name };
      inUse.value = 'this_account';
      return;
    }
    router.replace({
      name: 'settings_inbox_finish',
      params: { page: 'new', inbox_id: data.id },
    });
  } catch (error) {
    const code = error?.response?.data?.error;
    if (IN_USE[code]) inUse.value = IN_USE[code];
    else useAlert(errorMessageFor(code));
  } finally {
    isCreating.value = false;
  }
};
</script>

<template>
  <div class="h-full w-full p-6 col-span-6">
    <PageHeader :header-title="tk('TITLE')" :header-content="tk('DESC')" />
    <form class="flex flex-wrap flex-col mx-0" @submit.prevent="createChannel">
      <div class="flex-shrink-0 flex-grow-0 w-full mb-4">
        <label class="block mb-1 text-sm font-medium">{{
          tk('MODE.LABEL')
        }}</label>
        <div class="flex gap-2">
          <button
            type="button"
            class="flex-1 flex items-center justify-center gap-2 px-3 py-2 text-sm rounded-lg border"
            :class="
              !isAiAgent
                ? 'border-n-brand bg-n-alpha-2 text-n-slate-12'
                : 'border-n-weak text-n-slate-11'
            "
            @click="isAiAgent = false"
          >
            <span class="i-lucide-user size-4" />
            {{ tk('MODE.HUMAN') }}
          </button>
          <button
            type="button"
            class="flex-1 flex items-center justify-center gap-2 px-3 py-2 text-sm rounded-lg border"
            :class="
              isAiAgent
                ? 'border-n-brand bg-n-alpha-2 text-n-slate-12'
                : 'border-n-weak text-n-slate-11'
            "
            @click="isAiAgent = true"
          >
            <span class="i-lucide-bot size-4" />
            {{ tk('MODE.AI') }}
          </button>
        </div>
        <p class="mt-1 text-xs text-n-slate-11">{{ tk('MODE.HINT') }}</p>
      </div>

      <div v-if="!isAiAgent" class="flex-shrink-0 flex-grow-0">
        <label :class="{ error: v$.channelName.$error }">
          {{ tk('CHANNEL_NAME.LABEL') }}
          <input
            v-model="channelName"
            type="text"
            :placeholder="tk('CHANNEL_NAME.PLACEHOLDER')"
            @blur="v$.channelName.$touch"
          />
          <span v-if="v$.channelName.$error" class="message">
            {{ tk('CHANNEL_NAME.ERROR') }}
          </span>
        </label>
      </div>

      <div class="flex-shrink-0 flex-grow-0 mb-4">
        <CampoDeTelefone
          v-model="phone"
          :label="tk('PHONE.LABEL')"
          :rotulo-do-pais="tk('PHONE.COUNTRY')"
          :ajuda="tk('PHONE.SUBTITLE')"
          :erro="phoneError"
          alto
        />
      </div>

      <div
        v-if="inUse"
        role="alert"
        :data-em-uso="inUse"
        class="flex flex-col items-start w-full max-w-xl gap-2 p-4 mb-2 rounded-lg bg-n-amber-3 text-n-slate-12"
      >
        <template v-if="inUse === 'this_account' && existingInbox">
          <p class="mb-0 text-sm font-medium">
            {{
              t('INBOX_MGMT.ADD.WHATSAPP_API.IN_USE.THIS_ACCOUNT_TITLE', {
                nome: existingInbox.name,
              })
            }}
          </p>
          <p class="mb-0 text-sm">
            {{
              t('INBOX_MGMT.ADD.WHATSAPP_API.IN_USE.THIS_ACCOUNT_HELP', {
                nome: existingInbox.name,
              })
            }}
          </p>
          <NextButton
            type="button"
            class="min-h-11"
            :label="
              t('INBOX_MGMT.ADD.WHATSAPP_API.IN_USE.OPEN', {
                nome: existingInbox.name,
              })
            "
            @click="openExisting"
          />
        </template>
        <template v-else-if="inUse === 'other_account'">
          <p class="mb-0 text-sm font-medium">
            {{ tk('IN_USE.OTHER_ACCOUNT_TITLE') }}
          </p>
          <p class="mb-0 text-sm">{{ tk('IN_USE.OTHER_ACCOUNT_HELP') }}</p>
        </template>
        <template v-else>
          <p class="mb-0 text-sm font-medium">
            {{ tk('IN_USE.OUTSIDE_TITLE') }}
          </p>
          <p class="mb-0 text-sm">
            {{ tk('IN_USE.OUTSIDE_HELP') }}
          </p>
        </template>
        <p
          v-if="helpState === 'sent'"
          data-ajuda="sent"
          class="flex items-start gap-2 mb-0 text-sm font-medium text-n-slate-12"
        >
          <span
            class="i-lucide-circle-check size-4 mt-0.5 shrink-0 text-n-teal-11"
          />
          {{
            t('INBOX_MGMT.ADD.WHATSAPP_API.IN_USE.HELP_SENT', {
              email: myEmail,
            })
          }}
        </p>
        <p
          v-else-if="helpState === 'failed'"
          data-ajuda="failed"
          class="flex items-start gap-2 mb-0 text-sm font-medium text-n-slate-12"
        >
          <span
            class="i-lucide-circle-x size-4 mt-0.5 shrink-0 text-n-ruby-11"
          />
          {{ tk('IN_USE.HELP_FAILED') }}
        </p>
        <div class="flex flex-wrap gap-2">
          <NextButton
            type="button"
            class="min-h-11"
            color="slate"
            variant="outline"
            :label="tk('IN_USE.USE_ANOTHER')"
            @click="useAnotherNumber"
          />
          <NextButton
            v-if="inUse !== 'this_account' && helpState !== 'sent'"
            type="button"
            class="min-h-11"
            :color="helpState === 'failed' ? 'blue' : 'slate'"
            :variant="helpState === 'failed' ? 'solid' : 'outline'"
            icon="i-lucide-life-buoy"
            :is-loading="helpState === 'sending'"
            :label="tk('IN_USE.HELP')"
            @click="askForHelp"
          />
        </div>
      </div>

      <div class="w-full mt-4">
        <NextButton
          :is-loading="isCreating"
          :disabled="isCreating"
          type="submit"
          :color="inUse ? 'slate' : 'blue'"
          :variant="inUse ? 'outline' : 'solid'"
          :label="tk('SUBMIT_BUTTON')"
        />
      </div>
    </form>
  </div>
</template>
