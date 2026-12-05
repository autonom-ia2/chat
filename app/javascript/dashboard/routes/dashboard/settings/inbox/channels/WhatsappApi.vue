<script setup>
import { ref, computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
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
const phoneError = computed(() =>
  triedToCreate.value && !phone.value ? tk('PHONE.ERROR') : ''
);

const errorMessageFor = code => {
  const known = {
    invalid_phone: 'INVALID_PHONE',
    integration_not_configured: 'NOT_CONFIGURED',
    account_token_missing: 'NOT_CONFIGURED',
    phone_in_use_elsewhere: 'PHONE_IN_USE_ELSEWHERE',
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
    router.replace({
      name: 'settings_inbox_finish',
      params: { page: 'new', inbox_id: data.id },
    });
  } catch (error) {
    useAlert(errorMessageFor(error?.response?.data?.error));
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

      <div class="w-full mt-4">
        <NextButton
          :is-loading="isCreating"
          :disabled="isCreating"
          type="submit"
          solid
          blue
          :label="tk('SUBMIT_BUTTON')"
        />
      </div>
    </form>
  </div>
</template>
