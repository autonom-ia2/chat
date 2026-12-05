<script setup>
import { ref, computed, onMounted, onBeforeUnmount } from 'vue';
import { useRouter, useRoute } from 'vue-router';
import { useI18n } from 'vue-i18n';
import QRCode from 'qrcode';
import WahaInboxAPI from 'dashboard/api/wahaInbox';
import NextButton from 'dashboard/components-next/button/Button.vue';
import TrazerConversas from 'dashboard/components-next/conversa-canal/trazer-conversas/TrazerConversas.vue';
import AvisoMesmoCelular from 'dashboard/components-next/conversa-canal/faixa-whatsapp/AvisoMesmoCelular.vue';
import { semDataDeQueda } from 'dashboard/components-next/conversa-canal/faixa-whatsapp/useWhatsappCaido';
import {
  soDigitosDoTelefone,
  telefoneLegivel,
} from 'dashboard/components-next/conversa-canal/mais/telefoneDoPais';
import { qrSecondsLeft, formatSeconds } from 'dashboard/helper/wahaQrWindow';

const props = defineProps({
  inbox: {
    type: Object,
    required: true,
  },
  // #3326: quem recebeu convite e o membro da caixa usam esta mesma tela, cada um com a API dele.
  api: {
    type: Object,
    default: null,
  },
});

const { t } = useI18n();
const router = useRouter();
const route = useRoute();
const api = props.api || WahaInboxAPI;
// eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
const tk = (key, params) => t(`INBOX_MGMT.WAHA_CONNECTION.${key}`, params);

const status = ref('unknown');
const phone = ref('');
const inboxPhone = ref('');
const wrongPhone = ref(false);
// #3390: a sessão não existe mais no motor. O botão a refaz, e só se ela continuar faltando.
const sessionMissing = ref(false);
// O motor não respondeu (ou a consulta falhou). Antes da primeira resposta, a tela só diz que está verificando.
const noAnswer = ref(false);
// Só festeja a volta para quem viu a caixa fora nesta visita.
const wasOut = ref(false);
const neverSeenConnected = ref(false);
const reconnectFailed = ref(false);
// #3326: no meio da escolha do que trazer, uma consulta sem resposta não tira a pessoa da tela.
const choosing = ref(false);
const qrDataUrl = ref('');
const isReconnecting = ref(false);
// Posição do QR atual na rodada de pareamento (1..6) e quando ele apareceu.
const qrValue = ref('');
const qrIndex = ref(0);
const qrShownAt = ref(0);
const now = ref(Date.now());
// Desde quando a tela está em "Preparando" ou "Conectando". Uma sessão que perdeu a internet não sai disso sozinha.
const CONNECTING_LIMIT = 90 * 1000;
const connectingSince = ref(0);
// O QR Code muda sozinho: pareando, a cada 3 s. Nos outros estados, a cada 12 s.
const POLL_MS = 3000;
const SLOW_POLL_TICKS = 4;
let timer = null;
let clock = null;
let left = false;
let ticks = 0;
let pending = 0;

const connected = computed(() => status.value === 'connected');
// FAILED (rodada de QR esgotada) e STOPPED (sessão desligada): não chega QR
// novo sem reiniciar a sessão. O texto muda conforme o motivo.
const isExpired = computed(() =>
  ['failed', 'disconnected'].includes(status.value)
);
const isStopped = computed(() => status.value === 'disconnected');
// #3349: a configuração gravada na caixa não confere. Tentar de novo não resolve: a tela diz o que fazer, sem botão e sem consultar.
const isBlocked = computed(() => status.value === 'blocked');
// O código foi lido e o WhatsApp está terminando de conectar.
const isFinishing = computed(
  () => status.value === 'connecting' && Boolean(qrDataUrl.value)
);
const isTakingTooLong = computed(
  () =>
    status.value === 'connecting' &&
    now.value - connectingSince.value >= CONNECTING_LIMIT
);
const timeLeft = computed(() => {
  if (!qrIndex.value || !qrDataUrl.value) return '';
  const elapsed = Math.max(now.value - qrShownAt.value, 0) / 1000;
  return formatSeconds(qrSecondsLeft(qrIndex.value, elapsed));
});

// Sessão com outro nome no lugar do número não vira telefone na tela. O número não quebra no meio da linha.
const readablePhone = value => {
  const digits = soDigitosDoTelefone(value);
  const isPhone = digits && digits === String(value).replace('+', '');
  return isPhone
    ? telefoneLegivel(`+${digits}`)
        .replaceAll(' ', '\u00a0')
        .replaceAll('-', '\u2011')
    : '';
};
const connectedNumber = computed(() => readablePhone(phone.value));
const inboxNumber = computed(() =>
  readablePhone(inboxPhone.value || props.inbox.waha_phone_number)
);

const resetQr = () => {
  qrValue.value = '';
  qrIndex.value = 0;
  qrDataUrl.value = '';
};

const STATUS_META = {
  connected: { key: 'CONNECTED', tone: 'text-n-teal-11 bg-n-teal-3' },
  awaiting_scan: { key: 'AWAITING', tone: 'text-n-amber-11 bg-n-amber-3' },
  connecting: { key: 'CONNECTING', tone: 'text-n-amber-11 bg-n-amber-3' },
  unknown: { key: 'CHECKING', tone: 'text-n-slate-11 bg-n-alpha-2' },
};
const statusMeta = computed(() => {
  const meta = STATUS_META[status.value] || STATUS_META.unknown;
  // Conectado no número errado não é para parecer que está tudo certo.
  return connected.value && wrongPhone.value
    ? { ...meta, tone: STATUS_META.connecting.tone }
    : meta;
});

const renderQr = async value => {
  if (!value) {
    qrDataUrl.value = '';
    return;
  }
  try {
    qrDataUrl.value = await QRCode.toDataURL(value, { width: 240, margin: 1 });
  } catch {
    qrDataUrl.value = '';
  }
};

const stopPolling = () => {
  if (timer) clearInterval(timer);
  timer = null;
};
// Cada consulta prende uma linha do servidor enquanto o motor não responde: nunca duas ao mesmo tempo. Com a aba escondida, só
// pareando e devagar: o tempo que resta depende de ver cada QR Code, e cada um dura pelo menos 20 s.
const tick = () => {
  ticks += 1;
  if (pending) return;
  const pairing = ['awaiting_scan', 'connecting'].includes(status.value);
  if (document.hidden && !pairing) return;
  const fast = pairing && !document.hidden;
  // eslint-disable-next-line no-use-before-define
  if (fast || ticks % SLOW_POLL_TICKS === 0) poll();
};
// A resposta de um pedido pode chegar depois de a pessoa sair da tela.
const startPolling = () => {
  if (!timer && !left) timer = setInterval(tick, POLL_MS);
};

// Só a resposta da consulta mais recente vale: uma consulta disparada antes do
// "Mostrar outro QR Code" não pode trazer de volta o estado antigo.
let latestRequest = 0;

const setStatus = value => {
  if (value === 'connecting' && status.value !== 'connecting') {
    connectingSince.value = Date.now();
  }
  status.value = value;
};

const block = () => {
  latestRequest += 1;
  status.value = 'blocked';
  noAnswer.value = false;
  resetQr();
  stopPolling();
};

const readAnswer = data => {
  setStatus(data.status);
  phone.value = data.phone;
  inboxPhone.value = data.inbox_phone;
  wrongPhone.value = Boolean(data.wrong_phone);
  sessionMissing.value = Boolean(data.session_missing);
  // Voltou a ver a caixa: o aviso de que o pedido falhou já não vale.
  if (noAnswer.value && data.status !== 'unknown')
    reconnectFailed.value = false;
  noAnswer.value = data.status === 'unknown';
  if (isExpired.value || data.status === 'awaiting_scan') {
    wasOut.value = true;
    neverSeenConnected.value = semDataDeQueda(props.inbox);
  }
};

const poll = async () => {
  latestRequest += 1;
  const request = latestRequest;
  pending += 1;
  try {
    const { data } = await api.connection(props.inbox.id);
    if (request !== latestRequest) return;
    if (data.status === 'blocked') {
      block();
      return;
    }
    readAnswer(data);
    // QR nulo com a sessão aguardando leitura é passageiro: mantém a contagem.
    if (data.connected || isExpired.value) {
      resetQr();
    } else if (data.qr && data.qr !== qrValue.value) {
      qrValue.value = data.qr;
      qrIndex.value += 1;
      qrShownAt.value = Date.now();
      await renderQr(data.qr);
    }
    // Na tela do convite e do membro, conectou, acabou: cada consulta com a caixa conectada grava a volta outra vez.
    if (data.connected && props.api) stopPolling();
  } catch {
    if (request !== latestRequest) return;
    status.value = 'unknown';
    noAnswer.value = true;
  } finally {
    pending -= 1;
  }
};

const reconnect = async () => {
  // Sem ver o estado, a caixa pode estar boa: o servidor confere antes e não desfaz o login dela.
  const opcoes =
    noAnswer.value || sessionMissing.value ? [{ onlyIfOut: true }] : [];
  isReconnecting.value = true;
  reconnectFailed.value = false;
  latestRequest += 1;
  try {
    await api.reconnect(props.inbox.id, ...opcoes);
    noAnswer.value = false;
    setStatus('connecting');
    connectingSince.value = Date.now();
    wrongPhone.value = false;
    resetQr();
    startPolling();
    await poll();
  } catch (error) {
    const code = error?.response?.data?.error;
    if (code === 'connector_mismatch') block();
    // Ao membro, o servidor recusa a caixa que já está conectada: é só mostrar.
    else if (code === 'already_connected') await poll();
    else reconnectFailed.value = true;
  } finally {
    isReconnecting.value = false;
  }
};

const openConversations = () =>
  router.push({
    name: 'inbox_dashboard',
    params: { accountId: route.params.accountId, inbox_id: props.inbox.id },
  });

onMounted(() => {
  startPolling();
  clock = setInterval(() => {
    now.value = Date.now();
  }, 1000);
  poll();
});

onBeforeUnmount(() => {
  left = true;
  stopPolling();
  if (clock) clearInterval(clock);
});
</script>

<template>
  <div class="py-6">
    <div
      class="flex flex-col gap-4 p-5 border rounded-xl border-n-weak bg-n-solid-1"
    >
      <div class="flex items-center gap-3 min-w-0">
        <span
          class="flex items-center justify-center rounded-full shrink-0 size-10 bg-n-alpha-2"
        >
          <span class="i-lucide-message-circle size-5 text-n-slate-11" />
        </span>
        <div
          class="flex flex-wrap items-center min-w-0 text-sm font-medium gap-x-2 gap-y-1 text-n-slate-12"
        >
          <span>{{ connectedNumber || inbox.name }}</span>
          <span
            v-if="!isExpired && !isBlocked"
            class="inline-flex items-center gap-1 px-2 py-0.5 text-xs font-medium rounded-md"
            :class="statusMeta.tone"
          >
            <span class="rounded-full size-1.5 bg-current" />
            {{ tk(`STATUS.${statusMeta.key}`) }}
          </span>
        </div>
      </div>

      <!-- Quem gerencia e quem recebeu convite podem trocar o número da caixa: o sistema só avisa, e a pessoa escolhe. -->
      <div
        v-if="connected && wrongPhone"
        role="alert"
        data-conexao="outro-numero"
        class="flex flex-col items-center gap-3 px-4 py-8 text-center rounded-lg bg-n-amber-3"
      >
        <span class="size-8 text-n-amber-11 i-lucide-triangle-alert" />
        <p class="mb-0 text-base font-medium text-n-slate-12">
          {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.OUTRO_NUMERO') }}
        </p>
        <div class="text-sm leading-6 text-n-slate-12">
          <p class="mb-0">
            {{
              t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.CONECTADO_AGORA', {
                numero: connectedNumber,
              })
            }}
          </p>
          <p class="mb-0">
            {{
              t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.NUMERO_DA_CAIXA', {
                numero: inboxNumber,
              })
            }}
          </p>
        </div>
        <p class="max-w-md mb-0 text-sm text-n-slate-12">
          {{
            t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.OUTRO_NUMERO_AJUDA', {
              numero: inboxNumber,
            })
          }}
        </p>
        <p
          v-if="reconnectFailed"
          role="alert"
          class="max-w-md mb-0 text-sm font-medium text-n-ruby-11"
        >
          {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.NAO_DEU') }}
        </p>
        <NextButton
          :is-loading="isReconnecting"
          class="min-h-11 !text-n-slate-12 !outline-n-slate-9"
          color="slate"
          variant="outline"
          :label="t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.CONECTAR_CERTO')"
          @click="reconnect"
        />
      </div>

      <TrazerConversas
        v-else-if="connected || (choosing && noAnswer)"
        v-slot="{ adiou }"
        :inbox="inbox"
        :acabou-de-voltar="wasOut"
        :na-aba="!props.api"
        @ver-conversas="openConversations"
        @escolhendo="choosing = $event"
      >
        <div
          v-if="wasOut && !adiou"
          data-conexao="pronto"
          class="flex flex-col items-center gap-3 px-4 py-8 text-center border rounded-lg border-n-weak"
        >
          <span class="size-8 text-n-teal-11 i-lucide-circle-check" />
          <p class="mb-0 text-base font-medium text-n-slate-12">
            {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.PRONTO') }}
          </p>
          <p class="max-w-md mb-0 text-sm text-n-slate-11">
            {{
              neverSeenConnected
                ? t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.PRONTO_PRIMEIRA')
                : t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.PRONTO_AJUDA')
            }}
          </p>
          <NextButton
            class="min-h-11"
            :label="t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.VER_CONVERSAS')"
            @click="openConversations"
          />
        </div>

        <div
          v-else
          class="flex items-center gap-2 px-4 py-3 text-sm rounded-lg text-n-teal-11 bg-n-teal-3"
        >
          <span class="i-lucide-circle-check size-4" />
          {{ tk('CONNECTED_HELP') }}
        </div>
      </TrazerConversas>

      <div
        v-else-if="isExpired && wrongPhone"
        data-conexao="celular-errado"
        class="flex flex-col items-center gap-3 px-4 py-8 text-center border rounded-lg border-n-weak"
      >
        <span class="size-8 text-n-amber-11 i-lucide-triangle-alert" />
        <p role="alert" class="mb-0 text-base font-medium text-n-slate-12">
          {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.ERRADO') }}
        </p>
        <p class="max-w-md mb-0 text-sm text-n-slate-12">
          {{
            t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.ERRADO_AJUDA', {
              numero: inboxNumber,
            })
          }}
        </p>
        <p
          v-if="reconnectFailed"
          role="alert"
          class="max-w-md mb-0 text-sm font-medium text-n-ruby-11"
        >
          {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.NAO_DEU') }}
        </p>
        <NextButton
          :is-loading="isReconnecting"
          class="min-h-11"
          :label="t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.MOSTRAR_OUTRO')"
          @click="reconnect"
        />
      </div>

      <div
        v-else-if="isExpired"
        class="flex flex-col items-center gap-3 px-4 py-8 text-center border rounded-lg border-n-weak"
      >
        <span
          class="size-8 text-n-slate-10"
          :class="isStopped ? 'i-lucide-unplug' : 'i-lucide-timer-off'"
        />
        <p class="mb-0 text-base font-medium text-n-slate-12">
          <template v-if="!isStopped">
            {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.VENCEU') }}
          </template>
          <template v-else-if="neverSeenConnected">
            {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.NAO_CONECTADO') }}
          </template>
          <template v-else>
            {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.DESCONECTADO') }}
          </template>
        </p>
        <p
          v-if="reconnectFailed"
          role="alert"
          class="max-w-md mb-0 text-sm font-medium text-n-ruby-11"
        >
          {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.NAO_DEU') }}
        </p>
        <AvisoMesmoCelular :caixa="inbox.name" />
        <ol
          v-if="isStopped"
          class="max-w-md mb-0 text-sm leading-6 text-start list-decimal ps-5 text-n-slate-12"
        >
          <li>
            {{
              inboxNumber
                ? t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.PASSO_CELULAR', {
                    numero: inboxNumber,
                  })
                : t(
                    'CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.PASSO_CELULAR_SEM_NUMERO'
                  )
            }}
          </li>
          <li>{{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.PASSO_ABRIR') }}</li>
          <li>{{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.PASSO_BOTAO') }}</li>
        </ol>
        <p v-else class="max-w-md mb-0 text-sm text-n-slate-12">
          {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.VENCEU_AJUDA') }}
        </p>
        <NextButton
          :is-loading="isReconnecting"
          class="min-h-11"
          :label="
            isStopped
              ? t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.MOSTRAR_QR')
              : t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.MOSTRAR_OUTRO')
          "
          @click="reconnect"
        />
        <p class="mb-0 text-sm text-n-slate-11">
          {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.CONVERSAS_CONTINUAM') }}
        </p>
      </div>

      <div
        v-else-if="isBlocked"
        role="alert"
        data-conexao="nao-confere"
        class="flex flex-col items-center gap-3 px-4 py-8 text-center border rounded-lg border-n-weak"
      >
        <span class="size-8 text-n-amber-11 i-lucide-triangle-alert" />
        <p class="mb-0 text-base font-medium text-n-slate-12">
          {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.NAO_CONFERE') }}
        </p>
        <p class="max-w-md mb-0 text-sm text-n-slate-12">
          {{
            t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.NAO_CONFERE_AJUDA', {
              caixa: inbox.name,
            })
          }}
        </p>
      </div>

      <div
        v-else-if="noAnswer"
        class="flex flex-col items-center gap-3 px-4 py-8 text-center border rounded-lg border-n-weak"
      >
        <span class="size-8 text-n-slate-10 i-lucide-cloud-off" />
        <p class="mb-0 text-base font-medium text-n-slate-12">
          {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.SEM_RESPOSTA') }}
        </p>
        <p
          v-if="reconnectFailed"
          role="alert"
          class="max-w-md mb-0 text-sm font-medium text-n-ruby-11"
        >
          {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.NAO_DEU') }}
        </p>
        <p v-else class="max-w-md mb-0 text-sm text-n-slate-12">
          {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.SEM_RESPOSTA_AJUDA') }}
        </p>
        <NextButton
          :is-loading="isReconnecting"
          class="min-h-11"
          :label="t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.MOSTRAR_QR')"
          @click="reconnect"
        />
      </div>

      <div
        v-else-if="!qrDataUrl || isFinishing"
        class="flex flex-col items-center gap-3 px-4 py-8 text-center border rounded-lg border-n-weak"
      >
        <span
          class="i-lucide-loader-circle animate-spin motion-reduce:animate-none size-8 text-n-slate-10"
        />
        <template v-if="status === 'unknown'">
          <p class="mb-0 text-base font-medium text-n-slate-12">
            {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.VERIFICANDO') }}
          </p>
        </template>
        <template v-else-if="isFinishing">
          <p class="mb-0 text-base font-medium text-n-slate-12">
            {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.CONECTANDO') }}
          </p>
          <p class="max-w-md mb-0 text-sm text-n-slate-12">
            {{
              isTakingTooLong
                ? t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.NAO_DEU')
                : t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.CONECTANDO_AJUDA')
            }}
          </p>
        </template>
        <template v-else>
          <p class="mb-0 text-base font-medium text-n-slate-12">
            {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.PREPARANDO') }}
          </p>
          <p class="max-w-md mb-0 text-sm text-n-slate-12">
            {{
              isTakingTooLong
                ? t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.NAO_DEU')
                : t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.PREPARANDO_AJUDA')
            }}
          </p>
        </template>
        <NextButton
          v-if="isTakingTooLong"
          :is-loading="isReconnecting"
          class="min-h-11"
          :label="t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.MOSTRAR_OUTRO')"
          @click="reconnect"
        />
      </div>

      <div
        v-else
        class="flex flex-col items-center gap-3 px-4 py-6 text-center border rounded-lg border-n-weak"
      >
        <p class="mb-0 text-base font-medium text-n-slate-12">
          {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.APONTE') }}
        </p>
        <AvisoMesmoCelular :caixa="inbox.name" />
        <div
          class="flex items-center justify-center bg-white rounded-lg size-[240px] p-2"
        >
          <img :src="qrDataUrl" alt="QR Code" class="size-full" />
        </div>
        <p
          v-if="timeLeft"
          class="mb-0 text-sm font-medium tabular-nums text-n-slate-12"
        >
          {{ tk('TIME_LEFT', { time: timeLeft }) }}
        </p>
        <ol
          class="max-w-md mb-0 text-sm leading-6 text-start list-decimal ps-5 text-n-slate-12"
        >
          <li>
            {{
              inboxNumber
                ? t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.NO_CELULAR', {
                    numero: inboxNumber,
                  })
                : t(
                    'CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.NO_CELULAR_SEM_NUMERO'
                  )
            }}
          </li>
          <li>{{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.TOQUE_EM') }}</li>
          <li>
            {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.CONECTAR_APARELHO') }}
          </li>
        </ol>
        <p class="mb-0 text-sm text-n-slate-11">{{ tk('HINT') }}</p>
        <p
          v-if="reconnectFailed"
          role="alert"
          class="max-w-md mb-0 text-sm font-medium text-n-ruby-11"
        >
          {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.NAO_DEU') }}
        </p>
        <NextButton
          class="min-h-11"
          :is-loading="isReconnecting"
          icon="i-lucide-refresh-cw"
          color="slate"
          variant="outline"
          :label="t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.MOSTRAR_OUTRO')"
          @click="reconnect"
        />
      </div>
    </div>
  </div>
</template>
