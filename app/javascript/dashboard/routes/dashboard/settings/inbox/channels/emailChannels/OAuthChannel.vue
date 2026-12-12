<script setup>
import { ref, computed, onMounted } from 'vue';
import { useI18n } from 'vue-i18n';
import { addMonths, format, parseISO } from 'date-fns';

import microsoftClient from 'dashboard/api/channel/microsoftClient';
import googleClient from 'dashboard/api/channel/googleClient';
import EmailOauthAppAPI from 'dashboard/api/channel/emailOauthApp';
import SettingsSubPageHeader from '../../../SettingsSubPageHeader.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';
import ChoiceSelect from 'dashboard/components-next/choice-select/ChoiceSelect.vue';

import { useAlert } from 'dashboard/composables';
import { useMapGetter, useStore } from 'dashboard/composables/store';

const props = defineProps({
  provider: {
    type: String,
    required: true,
    validate: value => ['microsoft', 'google'].includes(value),
  },
  title: {
    type: String,
    required: true,
  },
  description: {
    type: String,
    required: true,
  },
  submitButtonText: {
    type: String,
    required: true,
  },
  errorMessage: {
    type: String,
    required: true,
  },
});

const { t, locale } = useI18n();
// eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
const tk = key => t(`INBOX_MGMT.OAUTH_CREDENTIALS.${key}`);

const isLoadingConfig = ref(true);
const isSaving = ref(false);
const isRequestingAuthorization = ref(false);

const configured = ref(false);
const source = ref(null);
const callbackUrl = ref('');
const clientId = ref('');
const clientSecret = ref('');
const tenantId = ref('');
// D11 (#3793): quantos meses vale o segredo que a pessoa acabou de criar no Azure ('' = não escolheu; 'nao_sei').
const validade = ref('');
const venceEmAtual = ref('');
const venceEmAtualEstimado = ref(false);
const acabouDeSalvar = ref(false);
// Quem tem acesso às caixas mas não às integrações não lê nem troca a chave (403): a tela diz a quem pedir.
const semPermissao = ref(false);
// Sem permissão, entrar sem o segredo colocado falha: o que fazer fica escrito embaixo do botão, não num alerta que some.
const faltaSegredo = ref(false);

const isMicrosoft = computed(() => props.provider === 'microsoft');
// 6 meses é o que o Azure sugere ao criar o segredo; vem primeiro. "Não sei" conta 6 meses, como estimativa.
const MESES_DE_VALIDADE = [6, 12, 18, 24, 3];
const MESES_SE_NAO_SABE = 6;
const opcoesDeValidade = computed(() => [
  ...MESES_DE_VALIDADE.map(meses => ({
    value: String(meses),
    label:
      meses === 6
        ? tk('SECRET_EXPIRY_RECOMMENDED')
        : t('INBOX_MGMT.OAUTH_CREDENTIALS.SECRET_EXPIRY_MONTHS', { meses }),
  })),
  { value: 'nao_sei', label: tk('SECRET_EXPIRY_UNKNOWN') },
]);
const naoSabe = computed(() => validade.value === 'nao_sei');
// O segredo novo vale a partir de hoje: o dia em que ele vence (estimado em 6 meses quando a pessoa não sabe).
const segredoVenceEm = computed(() => {
  if (!validade.value) return '';
  const meses = naoSabe.value ? MESES_SE_NAO_SABE : Number(validade.value);
  return format(addMonths(new Date(), meses), 'yyyy-MM-dd');
});
const dataLocal = valor =>
  valor
    ? parseISO(valor).toLocaleDateString(String(locale.value).replace('_', '-'))
    : '';
const venceEmAtualFormatado = computed(() => dataLocal(venceEmAtual.value));
const segredoVenceEmFormatado = computed(() => dataLocal(segredoVenceEm.value));
const ajudaDaValidade = computed(() => {
  if (naoSabe.value) return tk('SECRET_EXPIRY_UNKNOWN_HINT');
  if (validade.value)
    return t('INBOX_MGMT.OAUTH_CREDENTIALS.SECRET_EXPIRY_CHOSEN', {
      data: segredoVenceEmFormatado.value,
    });
  if (venceEmAtualFormatado.value)
    return t(
      venceEmAtualEstimado.value
        ? 'INBOX_MGMT.OAUTH_CREDENTIALS.SECRET_EXPIRY_CURRENT_ESTIMATED'
        : 'INBOX_MGMT.OAUTH_CREDENTIALS.SECRET_EXPIRY_CURRENT',
      { data: venceEmAtualFormatado.value }
    );
  return tk('SECRET_EXPIRY_HINT');
});
// Com o ID e o segredo colados, o botão só espera o prazo: o campo diz o que falta, em vez de o botão ficar cinza mudo.
// Em cinza até a pessoa passar pelo campo e sair sem escolher; aí, vermelho.
const prazoVisitado = ref(false);
const faltaAValidade = computed(
  () =>
    isMicrosoft.value &&
    !validade.value &&
    clientId.value.trim() !== '' &&
    clientSecret.value.trim() !== ''
);
// "da Microsoft", "do Google": o artigo muda com o provedor.
const doProvedor = computed(() =>
  tk(isMicrosoft.value ? 'OF_MICROSOFT' : 'OF_GOOGLE')
);
const prazoEmVermelho = computed(
  () => faltaAValidade.value && prazoVisitado.value
);
const mensagemDeSalvo = computed(() => {
  const botao = props.submitButtonText;
  if (!isMicrosoft.value || !venceEmAtualFormatado.value)
    return t('INBOX_MGMT.OAUTH_CREDENTIALS.SAVED_GOOGLE', { botao });
  return t(
    venceEmAtualEstimado.value
      ? 'INBOX_MGMT.OAUTH_CREDENTIALS.SAVED_MICROSOFT_ESTIMATED'
      : 'INBOX_MGMT.OAUTH_CREDENTIALS.SAVED_MICROSOFT',
    { data: venceEmAtualFormatado.value, botao }
  );
});

const store = useStore();
const agentes = useMapGetter('agents/getAgents');
// O nome de quem administra, quando é uma pessoa só; com mais de uma, ou sem a lista, "quem administra a conta".
const quemAdministra = computed(() => {
  const admins = (agentes.value || []).filter(
    agente => agente.role === 'administrator'
  );
  const nome =
    admins.length === 1 && (admins[0].available_name || admins[0].name);
  return nome || tk('NO_PERMISSION_WHO');
});
const client = computed(() =>
  isMicrosoft.value ? microsoftClient : googleClient
);
const canSave = computed(
  () =>
    clientId.value.trim() !== '' &&
    clientSecret.value.trim() !== '' &&
    (!isMicrosoft.value || validade.value !== '')
);

const appRegistrationUrl = computed(() =>
  isMicrosoft.value
    ? 'https://portal.azure.com/#view/Microsoft_AAD_RegisteredApps/ApplicationsListBlade'
    : 'https://console.cloud.google.com/apis/credentials'
);
const calendarSetupUrl = computed(() =>
  isMicrosoft.value
    ? 'https://learn.microsoft.com/graph/permissions-reference'
    : 'https://console.cloud.google.com/apis/library'
);

onMounted(async () => {
  try {
    const { data } = await EmailOauthAppAPI.get(props.provider);
    configured.value = data.configured;
    source.value = data.source;
    callbackUrl.value = data.callback_url;
    clientId.value = data.client_id || '';
    tenantId.value = data.tenant_id || '';
    venceEmAtual.value = data.segredo_vence_em || '';
    venceEmAtualEstimado.value = Boolean(data.segredo_vence_estimado);
  } catch (error) {
    configured.value = false;
    if (error?.response?.status === 403) {
      semPermissao.value = true;
      if (!agentes.value?.length) store.dispatch('agents/get');
    }
  } finally {
    isLoadingConfig.value = false;
  }
});

const copyCallback = async () => {
  try {
    await navigator.clipboard.writeText(callbackUrl.value);
    useAlert(tk('COPIED'));
  } catch (error) {
    useAlert(callbackUrl.value);
  }
};

const saveCredentials = async () => {
  if (!canSave.value) return;
  isSaving.value = true;
  try {
    await EmailOauthAppAPI.update(props.provider, {
      clientId: clientId.value.trim(),
      clientSecret: clientSecret.value.trim(),
      tenantId: isMicrosoft.value ? tenantId.value.trim() : undefined,
      segredoVenceEm: isMicrosoft.value ? segredoVenceEm.value : undefined,
      segredoVenceEstimado: isMicrosoft.value ? naoSabe.value : undefined,
    });
    configured.value = true;
    source.value = 'account';
    clientSecret.value = '';
    venceEmAtual.value = segredoVenceEm.value;
    venceEmAtualEstimado.value = naoSabe.value;
    validade.value = '';
    acabouDeSalvar.value = true;
  } catch (error) {
    useAlert(tk('SAVE_ERROR'));
  } finally {
    isSaving.value = false;
  }
};

const requestAuthorization = async () => {
  try {
    isRequestingAuthorization.value = true;
    faltaSegredo.value = false;
    const {
      data: { url },
    } = await client.value.generateAuthorization();
    window.location.href = url;
  } catch (error) {
    // Sem permissão e sem o segredo colocado, o erro genérico não leva a lugar nenhum: diz a quem pedir.
    const semChave =
      error?.response?.status === 422 &&
      error.response.data?.error === 'sem_chave_da_conta';
    if (semPermissao.value && semChave) faltaSegredo.value = true;
    else useAlert(props.errorMessage);
  } finally {
    isRequestingAuthorization.value = false;
  }
};
</script>

<template>
  <div class="h-full w-full p-6 col-span-6">
    <SettingsSubPageHeader
      :header-title="title"
      :header-content="description"
    />

    <div v-if="isLoadingConfig" class="mt-6 text-sm text-n-slate-11">
      {{ tk('LOADING') }}
    </div>

    <div v-else class="mt-6 flex flex-col lg:flex-row gap-8 items-start">
      <div class="w-full lg:w-[340px] lg:flex-none">
        <div
          v-if="semPermissao"
          role="status"
          class="flex flex-col gap-2 p-4 mb-4 rounded-lg bg-n-amber-2 border border-n-amber-6 text-sm text-n-slate-12"
        >
          <p class="m-0 font-medium">
            {{
              t('INBOX_MGMT.OAUTH_CREDENTIALS.NO_PERMISSION_TITLE', {
                doProvedor,
              })
            }}
          </p>
          <p class="m-0 text-n-slate-11">
            {{
              t('INBOX_MGMT.OAUTH_CREDENTIALS.NO_PERMISSION_TEXT', {
                quem: quemAdministra,
              })
            }}
          </p>
        </div>
        <form
          v-if="!configured && !semPermissao"
          class="flex flex-col gap-4 max-w-xl"
          @submit.prevent="saveCredentials"
        >
          <p class="text-sm text-n-slate-11">
            {{ isMicrosoft ? tk('INTRO_MICROSOFT') : tk('INTRO_GOOGLE') }}
          </p>

          <div
            v-if="callbackUrl"
            class="flex flex-col gap-1 p-3 rounded-lg bg-n-alpha-1 border border-n-weak"
          >
            <label class="text-xs font-medium text-n-slate-11">
              {{ tk('CALLBACK_LABEL') }}
            </label>
            <div class="flex items-center gap-2">
              <input
                :value="callbackUrl"
                readonly
                class="flex-1 min-w-0 px-2.5 py-1.5 text-xs font-mono truncate rounded-lg text-n-slate-12 bg-n-alpha-2 border border-n-weak focus:outline-none focus:border-n-brand"
                @focus="$event.target.select()"
              />
              <NextButton
                type="button"
                sm
                faded
                slate
                :label="tk('COPY')"
                @click="copyCallback"
              />
            </div>
          </div>

          <label>
            {{
              isMicrosoft ? tk('CLIENT_ID_MICROSOFT') : tk('CLIENT_ID_GOOGLE')
            }}
            <input
              v-model="clientId"
              type="text"
              :placeholder="
                isMicrosoft
                  ? tk('CLIENT_ID_MICROSOFT_PH')
                  : tk('CLIENT_ID_GOOGLE_PH')
              "
            />
          </label>

          <label>
            {{
              isMicrosoft
                ? tk('CLIENT_SECRET_MICROSOFT')
                : tk('CLIENT_SECRET_GOOGLE')
            }}
            <input
              v-model="clientSecret"
              type="password"
              autocomplete="off"
              :placeholder="tk('CLIENT_SECRET_PH')"
            />
          </label>

          <div
            v-if="isMicrosoft"
            class="flex flex-col gap-1"
            @focusout="prazoVisitado = true"
          >
            <label
              for="oauth-validade-do-segredo"
              class="text-sm font-medium text-n-slate-12"
            >
              {{ tk('SECRET_EXPIRY') }}
            </label>
            <ChoiceSelect
              v-model="validade"
              trigger-id="oauth-validade-do-segredo"
              :aria-label="tk('SECRET_EXPIRY')"
              described-by="oauth-validade-do-segredo-ajuda"
              :options="opcoesDeValidade"
              :placeholder="tk('SECRET_EXPIRY_PH')"
              :invalid="prazoEmVermelho"
            />
            <span
              id="oauth-validade-do-segredo-ajuda"
              class="text-xs"
              :class="prazoEmVermelho ? 'text-n-ruby-11' : 'text-n-slate-11'"
            >
              {{
                faltaAValidade ? tk('SECRET_EXPIRY_MISSING') : ajudaDaValidade
              }}
            </span>
          </div>

          <label v-if="isMicrosoft">
            {{ tk('TENANT_ID_MICROSOFT') }}
            <input
              v-model="tenantId"
              type="text"
              :placeholder="tk('TENANT_ID_MICROSOFT_PH')"
            />
            <span class="text-xs text-n-slate-11">
              {{ tk('TENANT_ID_MICROSOFT_HINT') }}
            </span>
          </label>

          <div>
            <NextButton
              :is-loading="isSaving"
              :disabled="!canSave"
              type="submit"
              solid
              blue
              :label="tk('SAVE_AND_CONTINUE')"
            />
          </div>
        </form>

        <form v-else @submit.prevent="requestAuthorization">
          <div
            v-if="acabouDeSalvar"
            role="status"
            class="flex flex-col gap-2 mb-3 p-3 rounded-lg bg-n-teal-2 border border-n-teal-6 text-sm text-n-slate-12"
          >
            <p class="m-0">{{ mensagemDeSalvo }}</p>
            <router-link
              :to="{ name: 'settings_inbox_list' }"
              class="font-medium underline text-n-brand"
            >
              {{ tk('BACK_TO_CHANNELS') }}
            </router-link>
          </div>
          <p v-if="semPermissao" class="text-xs text-n-slate-11 mb-3">
            {{
              t('INBOX_MGMT.OAUTH_CREDENTIALS.NO_PERMISSION_CONNECT', {
                botao: submitButtonText,
                quem: quemAdministra,
              })
            }}
          </p>
          <p
            v-if="isMicrosoft && venceEmAtualFormatado && !acabouDeSalvar"
            class="text-sm text-n-slate-12 mb-1"
          >
            {{
              t(
                venceEmAtualEstimado
                  ? 'INBOX_MGMT.OAUTH_CREDENTIALS.SECRET_EXPIRY_SUMMARY_ESTIMATED'
                  : 'INBOX_MGMT.OAUTH_CREDENTIALS.SECRET_EXPIRY_SUMMARY',
                { data: venceEmAtualFormatado }
              )
            }}
          </p>
          <p v-if="source === 'account'" class="text-xs text-n-slate-11 mb-3">
            {{ tk('USING_ACCOUNT_APP') }}
            <button
              type="button"
              class="underline text-n-brand"
              @click="configured = false"
            >
              {{ tk('EDIT_APP') }}
            </button>
          </p>
          <NextButton
            :is-loading="isRequestingAuthorization"
            type="submit"
            :solid="!acabouDeSalvar"
            :faded="acabouDeSalvar"
            blue
            :label="submitButtonText"
          />
          <p
            v-if="faltaSegredo"
            role="alert"
            class="text-sm text-n-ruby-11 mt-2"
          >
            {{
              t('INBOX_MGMT.OAUTH_CREDENTIALS.NO_PERMISSION_MISSING', {
                quem: quemAdministra,
                doProvedor,
              })
            }}
          </p>
        </form>
      </div>

      <aside
        aria-labelledby="oauth-guide-title"
        class="w-full lg:flex-1 flex flex-col gap-5 p-5 h-fit rounded-lg bg-n-alpha-1 border border-n-weak"
      >
        <h3 id="oauth-guide-title" class="text-sm font-medium text-n-slate-12">
          {{ tk('GUIDE_TITLE') }}
        </h3>

        <ul class="flex flex-col gap-2.5 text-sm text-n-slate-11">
          <li>{{ tk('GUIDE_CAPABILITY_INBOX') }}</li>
          <li>
            {{
              isMicrosoft
                ? tk('GUIDE_CAPABILITY_OUTBOX_MICROSOFT')
                : tk('GUIDE_CAPABILITY_OUTBOX_GOOGLE')
            }}
          </li>
          <li class="flex flex-col gap-0.5">
            <span class="flex items-center gap-2">
              {{ tk('GUIDE_CAPABILITY_CALENDAR') }}
              <span
                class="px-1.5 py-0.5 text-xs font-semibold uppercase rounded text-n-amber-11 bg-n-amber-3"
              >
                {{ tk('GUIDE_BADGE_REQUIRED') }}
              </span>
            </span>
            <span class="text-xs text-n-slate-10">
              {{ tk('GUIDE_CAPABILITY_CALENDAR_DESC') }}
            </span>
          </li>
        </ul>

        <div class="flex flex-col gap-1">
          <h4 class="text-xs font-medium text-n-slate-12">
            {{ tk('GUIDE_AFTER_AUTH_TITLE') }}
          </h4>
          <p class="text-sm text-n-slate-11">
            {{ tk('GUIDE_AFTER_AUTH_TEXT') }}
          </p>
        </div>

        <div class="flex flex-col gap-2">
          <h4 class="text-xs font-medium text-n-slate-12">
            {{ tk('GUIDE_STEPS_TITLE') }}
          </h4>
          <ol
            class="list-decimal list-inside flex flex-col gap-2 text-sm text-n-slate-11 marker:text-n-slate-10"
          >
            <li>
              {{ tk('GUIDE_STEP_APP') }} — {{ tk('GUIDE_STEP_APP_DESC') }}
              <a
                :href="appRegistrationUrl"
                target="_blank"
                rel="noopener noreferrer"
                class="text-n-brand hover:underline"
              >
                {{
                  isMicrosoft
                    ? tk('GUIDE_STEP_APP_LINK_MICROSOFT')
                    : tk('GUIDE_STEP_APP_LINK_GOOGLE')
                }}
              </a>
            </li>
            <li>
              <span class="inline-flex items-center gap-2">
                {{
                  isMicrosoft
                    ? tk('GUIDE_STEP_CALENDAR')
                    : tk('GUIDE_STEP_APIS')
                }}
                <span
                  class="px-1.5 py-0.5 text-xs font-semibold uppercase rounded text-n-amber-11 bg-n-amber-3"
                >
                  {{ tk('GUIDE_BADGE_MANDATORY') }}
                </span>
              </span>
              —
              {{
                isMicrosoft
                  ? tk('GUIDE_STEP_CALENDAR_MICROSOFT')
                  : tk('GUIDE_STEP_CALENDAR_GOOGLE')
              }}
              <a
                :href="calendarSetupUrl"
                target="_blank"
                rel="noopener noreferrer"
                class="text-n-brand hover:underline"
              >
                {{
                  isMicrosoft
                    ? tk('GUIDE_STEP_CALENDAR_LINK_MICROSOFT')
                    : tk('GUIDE_STEP_CALENDAR_LINK_GOOGLE')
                }}
              </a>
            </li>
            <li>
              {{ tk('GUIDE_STEP_REDIRECT') }} —
              {{ tk('GUIDE_STEP_REDIRECT_DESC') }}
            </li>
            <li>
              {{ tk('GUIDE_STEP_SAVE') }} — {{ tk('GUIDE_STEP_SAVE_DESC') }}
            </li>
          </ol>
        </div>

        <div
          class="flex flex-col gap-1 p-3 rounded-lg bg-n-amber-2 border border-n-amber-5"
        >
          <h4 class="text-xs font-medium text-n-amber-11">
            {{ tk('GUIDE_REQUIREMENT_TITLE') }}
          </h4>
          <p class="text-sm text-n-slate-11">
            {{
              isMicrosoft
                ? tk('GUIDE_REQUIREMENT_MICROSOFT')
                : tk('GUIDE_REQUIREMENT_GOOGLE')
            }}
          </p>
        </div>

        <details class="text-sm text-n-slate-11">
          <summary class="cursor-pointer text-xs font-medium text-n-slate-12">
            {{ tk('GUIDE_SCOPES_EXPAND') }}
          </summary>
          <p class="mt-2 break-words">
            {{
              isMicrosoft
                ? tk('GUIDE_SCOPES_MICROSOFT')
                : tk('GUIDE_SCOPES_GOOGLE')
            }}
          </p>
        </details>
      </aside>
    </div>
  </div>
</template>
