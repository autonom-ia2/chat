<script setup>
import { ref, computed, watch, onMounted, onBeforeUnmount } from 'vue';
import { useI18n } from 'vue-i18n';
import QRCode from 'qrcode';
import { useAlert } from 'dashboard/composables';
import WhatsappHybridAPI from 'dashboard/api/whatsappHybrid';
import Button from 'dashboard/components-next/button/Button.vue';
import { qrSecondsLeft, formatSeconds } from 'dashboard/helper/wahaQrWindow';
import {
  stoppedKeyFor,
  statusKeyFor,
  phaseFor,
  phoneLabel,
  PHASE_TONES,
} from './whatsappHybridState';
import WhatsappHybridHeroi from './components/WhatsappHybridHeroi.vue';
import WhatsappHybridConnect from './components/WhatsappHybridConnect.vue';
import WhatsappHybridPairing from './components/WhatsappHybridPairing.vue';
import WhatsappHybridStopped from './components/WhatsappHybridStopped.vue';
import WhatsappHybridPaused from './components/WhatsappHybridPaused.vue';
import WhatsappHybridNotices from './components/WhatsappHybridNotices.vue';
import WhatsappHybridLimits from './components/WhatsappHybridLimits.vue';
import WhatsappHybridRisk from './components/WhatsappHybridRisk.vue';
import WhatsappHybridRouting from './components/WhatsappHybridRouting.vue';
import WhatsappHybridStats from './components/WhatsappHybridStats.vue';
import WhatsappHybridPause from './components/WhatsappHybridPause.vue';
import WhatsappHybridDisconnect from './components/WhatsappHybridDisconnect.vue';

// Aba "WhatsApp API" da caixa WhatsApp Oficial (chat#1067): a mesma caixa ganha um segundo
// caminho de envio, usado depois de 24 horas da última mensagem do cliente.
// chat#1487 — no padrão das telas novas: herói escuro com o selo do estado, uma caixa de situação com uma ação
// principal por estado, cartões arredondados e as ações raras (pausar, desconectar) no fim, com confirmação.
const props = defineProps({
  inbox: { type: Object, required: true },
});

const { t } = useI18n();
// eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
const tk = key => t(`INBOX_MGMT.WHATSAPP_HYBRID.${key}`);

const QR_POLL_MS = 3000;
// O mesmo tempo da tela de conexão da caixa comum (#3407 frente C): passado isso, a tela continua tentando e mostra também a Ajuda.
const HELP_AFTER = 10 * 60 * 1000;
const CONNECTED_POLL_TICKS = 10;
const HIDDEN_POLL_TICKS = 4;

const state = ref({ status: 'loading' });
const qrDataUrl = ref('');
const pairingCode = ref('');
const isBusy = ref(false);
// Posição do QR atual na rodada de pareamento (1..6) e quando ele apareceu.
const qrValue = ref('');
const qrIndex = ref(0);
const qrShownAt = ref(0);
const now = ref(Date.now());
let timer = null;
let clock = null;
let ticks = 0;
let pending = 0;

const phase = computed(() => phaseFor(state.value));
const connected = computed(() => phase.value === 'connected');
const paused = computed(() => phase.value === 'paused');
const stoppedKey = computed(() => stoppedKeyFor(state.value));
const statusKey = computed(() => statusKeyFor(state.value));
const statusLabel = computed(() =>
  ['loading', 'unavailable'].includes(phase.value)
    ? ''
    : tk(`STATUS.${statusKey.value}`)
);
const phaseTone = computed(
  () => PHASE_TONES[phase.value] || 'bg-n-solid-1 ring-n-weak'
);
const hasConnection = computed(
  () => !['loading', 'unavailable', 'not_connected'].includes(phase.value)
);
// Desde quando a aba não abre. A Ajuda aparece junto depois de HELP_AFTER, e some quando a aba volta.
const unavailableSince = ref(0);
watch(phase, (atual, antes) => {
  if (atual === 'unavailable' && antes !== 'unavailable') {
    unavailableSince.value = Date.now();
  } else if (atual !== 'unavailable') {
    unavailableSince.value = 0;
  }
});
const helpToo = computed(
  () =>
    unavailableSince.value > 0 &&
    now.value - unavailableSince.value >= HELP_AFTER
);

const timeLeft = computed(() => {
  if (!qrIndex.value || !qrDataUrl.value) return '';
  const elapsed = Math.max(now.value - qrShownAt.value, 0) / 1000;
  return formatSeconds(qrSecondsLeft(qrIndex.value, elapsed));
});

const resetQr = () => {
  qrValue.value = '';
  qrIndex.value = 0;
  qrDataUrl.value = '';
};

const renderQr = async value => {
  qrDataUrl.value = value
    ? await QRCode.toDataURL(value, { width: 240, margin: 1 }).catch(() => '')
    : '';
};

const apply = async data => {
  state.value = data;
  if (phaseFor(data) !== 'pairing') {
    resetQr();
    if (data.connected) pairingCode.value = '';
    return;
  }
  // QR nulo com a sessão aguardando leitura é passageiro: mantém a contagem.
  if (data.qr && data.qr !== qrValue.value) {
    qrValue.value = data.qr;
    qrIndex.value += 1;
    qrShownAt.value = Date.now();
    await renderQr(data.qr);
  }
};

// Pedido que pegou o servidor do WhatsApp sem resposta (#3407): a tela o faz sozinha quando ele voltar, se a aba ainda estiver
// num ponto em que o pedido faz sentido. Se outra pessoa já resolveu (o celular conectou, por exemplo), nada é pedido por cima.
let waiting = null;
let leaving = false;
// Onde o pedido ainda faz sentido quando o servidor volta. Conectar cria a conexão antes de o servidor falhar: ela volta como
// desconectada. Novo QR Code pedido no meio do pareamento não se repete: a sessão pode estar conectando com o celular que acabou
// de ler o QR Code, e a tela mostra sozinha o QR Code que o servidor tiver.
const STILL_MAKES_SENSE = {
  not_connected: ['not_connected', 'stopped'],
  stopped: ['stopped'],
  wrong_number: ['wrong_number', 'stopped'],
  paused: ['paused'],
};
const isEngineDown = error =>
  error?.response?.data?.error === 'engine_unavailable';

const continueWaiting = data => {
  if (!waiting || leaving) return;
  const { again, from } = waiting;
  waiting = null;
  const phases = STILL_MAKES_SENSE[from] || ['stopped'];
  if (phases.includes(phaseFor(data))) again();
};

const load = async () => {
  pending += 1;
  try {
    const { data } = await WhatsappHybridAPI.show(props.inbox.id);
    await apply(data);
    continueWaiting(data);
  } catch (error) {
    state.value = {
      status: 'unavailable',
      noAnswer: isEngineDown(error),
      resuming: waiting?.kind,
    };
  } finally {
    pending -= 1;
  }
};

// O quadro fica onde está, com o botão carregando: trocar pelo bloco cinza parecia que nada tinha acontecido.
const retrying = ref(false);
const retry = async () => {
  if (pending) return;
  retrying.value = true;
  await load();
  retrying.value = false;
};

// Um pedido por vez (#3407): o botão só mostra que está carregando, e o segundo toque abriria outro QR Code por cima do primeiro.
// again: o pedido que a tela repete sozinha quando o servidor do WhatsApp voltar. kind: RESUME religa sem QR Code; QR (conectar e
// novo QR Code) termina num QR Code que a pessoa precisa ler.
const run = async (action, errorKey, again = null, kind = 'QR') => {
  if (isBusy.value) return;
  isBusy.value = true;
  const from = phase.value;
  try {
    const response = await action();
    if (response?.data?.status) await apply(response.data);
  } catch (error) {
    if (again && isEngineDown(error)) {
      waiting = { again, from, kind };
      state.value = { status: 'unavailable', noAnswer: true, resuming: kind };
    } else {
      useAlert(tk(typeof errorKey === 'function' ? errorKey(error) : errorKey));
    }
  } finally {
    isBusy.value = false;
  }
};

const connect = () =>
  run(
    () => WhatsappHybridAPI.connect(props.inbox.id),
    'ERRORS.CONNECT',
    connect
  );

const requestCode = () =>
  run(async () => {
    const { data } = await WhatsappHybridAPI.requestCode(props.inbox.id);
    pairingCode.value = data.code;
  }, 'ERRORS.CODE');

// Conexão pausada religando (#1487): o servidor pede outra tentativa em alguns segundos. A tela tenta sozinha (#3407), e o
// aviso só aparece se ela ainda não tiver voltado depois disso.
const WAKING_WAIT_MS = 3000;
const WAKING_TRIES = 5;
let waitTimer = null;
const isWaking = error => error?.response?.data?.error === 'waking';
const reconnectErrorKey = error =>
  isWaking(error) ? 'ERRORS.WAKING' : 'ERRORS.CONNECT';

const askReconnect = async (tries = WAKING_TRIES) => {
  try {
    await WhatsappHybridAPI.reconnect(props.inbox.id);
  } catch (error) {
    if (!isWaking(error) || tries <= 1 || leaving) throw error;
    await new Promise(resolve => {
      waitTimer = setTimeout(resolve, WAKING_WAIT_MS);
    });
    // Quem saiu da tela não pediu outro QR Code.
    if (!leaving) await askReconnect(tries - 1);
  }
};

const reconnect = () =>
  run(
    async () => {
      resetQr();
      pairingCode.value = '';
      await askReconnect();
      await load();
    },
    reconnectErrorKey,
    reconnect
  );

const save = settings =>
  run(
    () => WhatsappHybridAPI.updateSettings(props.inbox.id, settings),
    'ERRORS.SAVE'
  );

const pause = () =>
  run(() => WhatsappHybridAPI.pause(props.inbox.id), 'ERRORS.PAUSE');

// Retomar religa sem QR; se o WhatsApp tiver desvinculado o aparelho, a resposta já traz o QR.
const resume = () =>
  run(
    () => WhatsappHybridAPI.resume(props.inbox.id),
    'ERRORS.RESUME',
    resume,
    'RESUME'
  );

// #3451: desistir da espera pelo IP diz que deu certo; a tela seguinte só mostra "Não conectado".
const disconnect = () =>
  run(async () => {
    const gaveUp = phase.value === 'preparing';
    await WhatsappHybridAPI.disconnect(props.inbox.id);
    await load();
    if (gaveUp) useAlert(tk('GIVE_UP.DONE'));
  }, 'ERRORS.DISCONNECT');

// Pareando: consulta a cada 3 s. Conectado: a cada 30 s, para a tela mostrar na hora
// se o celular desconectar (o servidor também revalida antes de cada envio).
// Cada consulta prende uma linha do servidor enquanto o motor não responde: nunca duas ao mesmo tempo. Com a aba escondida, só
// pareando e a cada 12 s: o tempo que resta depende de ver cada QR Code, e cada um dura pelo menos 20 s.
onMounted(() => {
  load();
  timer = setInterval(() => {
    ticks += 1;
    if (pending) return;
    if (phase.value === 'pairing') {
      if (!document.hidden || ticks % HIDDEN_POLL_TICKS === 0) load();
      return;
    }
    // A aba não abriu (#3388, #3407): ela volta sozinha quando o servidor responder. Com um pedido guardado, tenta também com a
    // aba do navegador escondida: a pessoa foi atender e volta com o pedido feito.
    if (phase.value === 'unavailable') {
      const tryNow = waiting || !document.hidden;
      if (tryNow && ticks % HIDDEN_POLL_TICKS === 0) load();
      return;
    }
    // #3451: esperando o IP do número, confere a cada 12 s e mostra o QR Code assim que a conexão ligar.
    if (phase.value === 'preparing') {
      if (!document.hidden && ticks % HIDDEN_POLL_TICKS === 0) load();
      return;
    }
    const connectedPoll =
      state.value.connected && ticks % CONNECTED_POLL_TICKS === 0;
    if (connectedPoll && !document.hidden) load();
  }, QR_POLL_MS);
  clock = setInterval(() => {
    now.value = Date.now();
  }, 1000);
});

onBeforeUnmount(() => {
  leaving = true;
  clearTimeout(waitTimer);
  if (timer) clearInterval(timer);
  if (clock) clearInterval(clock);
});
</script>

<template>
  <div class="flex flex-col w-full max-w-3xl gap-5 py-6">
    <WhatsappHybridHeroi :status-key="statusKey" :status-label="statusLabel" />

    <div
      v-if="phase === 'loading'"
      data-hybrid-loading
      aria-busy="true"
      class="h-48 rounded-2xl bg-n-alpha-2 animate-pulse"
    >
      <span class="sr-only">{{ tk('LOADING') }}</span>
    </div>

    <section
      v-else-if="phase === 'unavailable'"
      data-hybrid-error
      role="alert"
      class="flex flex-col items-start gap-3 p-5 sm:p-6 rounded-2xl ring-1 ring-inset ring-n-weak bg-n-solid-1"
    >
      <span
        class="size-8 i-lucide-cloud-off text-n-slate-11"
        aria-hidden="true"
      />
      <h2 class="m-0 text-lg font-semibold text-n-slate-12 text-balance">
        {{
          state.noAnswer || state.resuming
            ? tk('ENGINE_DOWN')
            : tk('LOAD_ERROR')
        }}
      </h2>
      <p class="mb-0 text-base leading-relaxed text-n-slate-12">
        {{
          state.resuming
            ? tk(`ENGINE_DOWN_${state.resuming}`)
            : tk('LOAD_RETRYING')
        }}
      </p>
      <p
        v-if="helpToo"
        data-hybrid-help
        class="mb-0 text-base leading-relaxed text-n-slate-12"
      >
        {{
          t('INBOX_MGMT.WHATSAPP_HYBRID.HELP_AFTER_WAIT', {
            caixa: inbox.name,
          })
        }}
      </p>
      <p class="flex items-center gap-2 mb-0 text-sm text-n-slate-11">
        <span
          class="size-4 i-lucide-loader-circle animate-spin"
          aria-hidden="true"
        />
        {{ tk('RETRYING_NOTE') }}
      </p>
      <Button
        icon="i-lucide-refresh-cw"
        color="slate"
        variant="outline"
        class="min-h-11"
        :is-loading="retrying"
        :label="tk('RETRY')"
        @click="retry"
      />
      <p class="mb-0 text-sm text-n-slate-11">
        {{ tk('OFFICIAL_KEEPS_WORKING') }}
      </p>
    </section>

    <template v-else>
      <section
        data-situacao
        :data-phase="phase"
        aria-live="polite"
        class="p-5 sm:p-6 rounded-2xl ring-1 ring-inset"
        :class="phaseTone"
      >
        <WhatsappHybridConnect
          v-if="phase === 'not_connected'"
          :is-busy="isBusy"
          @connect="connect"
        />
        <WhatsappHybridPaused
          v-else-if="paused"
          :is-busy="isBusy"
          :preparing="Boolean(state.preparing)"
          @resume="resume"
        />
        <div
          v-else-if="phase === 'preparing'"
          data-hybrid-preparing
          role="status"
          class="flex flex-col items-start gap-2"
        >
          <span
            class="size-8 i-lucide-clock-3 text-n-slate-10"
            aria-hidden="true"
          />
          <h2 class="m-0 text-lg font-semibold text-n-slate-12 text-balance">
            {{ tk('WAITING_IP.TITLE') }}
          </h2>
          <p class="mb-0 text-base leading-relaxed text-n-slate-12">
            {{ tk('WAITING_IP.HELP') }}
          </p>
          <p class="mb-0 text-sm text-n-slate-11">
            {{ tk('WAITING_IP.TEAM') }}
          </p>
          <p class="mb-0 text-sm text-n-slate-11">
            {{ tk('OFFICIAL_KEEPS_WORKING') }}
          </p>
          <p class="mb-0 text-sm text-n-slate-11">
            {{
              t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.AJUDA_SE_QUISER', {
                caixa: inbox.name,
              })
            }}
          </p>
        </div>
        <WhatsappHybridStopped
          v-else-if="phase === 'stopped'"
          :stopped-key="stoppedKey"
          :is-busy="isBusy"
          @reconnect="reconnect"
        />
        <WhatsappHybridPairing
          v-else-if="phase === 'pairing'"
          :qr-data-url="qrDataUrl"
          :time-left="timeLeft"
          :pairing-code="pairingCode"
          :is-busy="isBusy"
          @request-code="requestCode"
          @new-qr="reconnect"
        />
        <div v-else class="flex flex-col items-start gap-2">
          <span
            class="size-8"
            :class="
              connected
                ? 'i-lucide-circle-check text-n-teal-10'
                : 'i-lucide-circle-alert text-n-ruby-10'
            "
            aria-hidden="true"
          />
          <h2 class="m-0 text-lg font-semibold text-n-slate-12">
            {{
              connected
                ? tk('STATE.CONNECTED_TITLE')
                : tk('STATE.WRONG_NUMBER_TITLE')
            }}
          </h2>
          <p class="mb-0 text-base leading-relaxed text-n-slate-12">
            {{
              connected
                ? t('INBOX_MGMT.WHATSAPP_HYBRID.CONNECTED_HELP', {
                    phone: phoneLabel(state.phone),
                  })
                : t('INBOX_MGMT.WHATSAPP_HYBRID.WRONG_NUMBER', {
                    phone: phoneLabel(state.phone),
                  })
            }}
          </p>
          <!-- #3407: sem o botão, a pessoa precisava achar "Desconectar" em outro lugar e começar de novo. -->
          <Button
            v-if="phase === 'wrong_number'"
            data-hybrid-right-phone
            color="slate"
            variant="outline"
            class="min-h-11"
            :is-loading="isBusy"
            :label="tk('CONNECT_RIGHT_PHONE')"
            @click="reconnect"
          />
        </div>
      </section>

      <WhatsappHybridNotices
        :same-number-inboxes="state.same_number_inboxes || []"
        :show-app-reminder="connected || paused"
      />

      <template v-if="connected">
        <WhatsappHybridLimits :state="state" :now="now" />
        <WhatsappHybridRisk
          :accepted="Boolean(state.risk_accepted)"
          :is-busy="isBusy"
          @change="value => save({ risk_accepted: value })"
        />
        <WhatsappHybridRouting
          v-if="state.risk_accepted"
          :state="state"
          @save="save"
        />
        <WhatsappHybridStats :stats="state.stats" />
      </template>

      <section
        v-if="hasConnection"
        data-hybrid-more
        class="flex flex-col gap-3 pt-5 border-t border-n-weak"
      >
        <h2 class="m-0 text-base font-semibold text-n-slate-12">
          {{ tk('MORE.TITLE') }}
        </h2>
        <div class="flex flex-col gap-2 sm:flex-row sm:flex-wrap">
          <WhatsappHybridPause
            v-if="connected"
            :is-busy="isBusy"
            @confirm="pause"
          />
          <WhatsappHybridDisconnect
            :is-busy="isBusy"
            :give-up="phase === 'preparing'"
            @confirm="disconnect"
          />
        </div>
      </section>
    </template>
  </div>
</template>
