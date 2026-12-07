<script setup>
import { ref, computed, watch, onMounted, onBeforeUnmount } from 'vue';
import { useRouter, useRoute } from 'vue-router';
import { useI18n } from 'vue-i18n';
import QRCode from 'qrcode';
import WahaInboxAPI from 'dashboard/api/wahaInbox';
import NextButton from 'dashboard/components-next/button/Button.vue';
import PedirAjudaPorEmail from '../components/PedirAjudaPorEmail.vue';
import TrazerConversas from 'dashboard/components-next/conversa-canal/trazer-conversas/TrazerConversas.vue';
import AvisoMesmoCelular from 'dashboard/components-next/conversa-canal/faixa-whatsapp/AvisoMesmoCelular.vue';
import BloqueioDoWhatsapp from 'dashboard/components-next/conversa-canal/faixa-whatsapp/BloqueioDoWhatsapp.vue';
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
// #3407: por que o último toque não deu. `engine`: o motor não respondeu, e a tela tenta sozinha a cada minuto. `failed`: já tentou de
// novo sozinha uma vez e não deu.
const problem = ref('');
const problemSince = ref(0);
// Depois disto sem o motor responder, a tela também diz como falar com a gente.
const HELP_AFTER = 10 * 60 * 1000;
// #3407: sem QR Code e sem sair do lugar, a tela recomeça sozinha (aos 90 s preparando, ou aos 20 s esperando a leitura sem código
// para oferecer), quantas vezes for preciso. Da segunda vez em diante, também diz quem resolve.
const stuckRestarts = ref(0);
// #3407 E14: outra pessoa está conectando esta caixa agora (o nome, ou vazio). null: ninguém.
const otherPerson = ref(null);
// #3419: o WhatsApp bloqueou o número (`banned`), com o fim do bloqueio e o motivo quando o motor informa; ou a conexão parou por
// um problema do nosso lado (`engine_issue`). Nos dois, QR Code não resolve. Quem pode pôr outro número na caixa e, se não pode,
// a quem pedir: o servidor diz.
const ban = ref(null);
const canChangeNumber = ref(!props.api);
const askNames = ref([]);
// Quem gerencia escolheu atender com outro número enquanto este está bloqueado: o QR Code é para o celular do outro.
const otherNumber = ref(false);
// Desistiu do outro número, e o login deste já foi descartado: lê o QR Code com o próprio número de novo.
const sameNumber = ref(false);
// Viu o bloqueio nesta visita: no "Pronto", nada chegou enquanto estava bloqueado.
const sawBan = ref(false);
// O outro número leu o QR Code e a caixa passou a funcionar com ele.
const switchedNumber = ref(false);
// #3407 E18: o convite foi desfeito, ou a pessoa saiu da caixa, com a tela aberta.
const lostAccess = ref(false);
// #3407 frente D: por que a configuração não confere. `other_account`: o número está numa caixa de outra conta. `same_account`: numa
// outra caixa desta conta (`otherInbox`). `outside`: num sistema fora deste painel. Vazio: o motivo antigo, sem detalhe.
const blockReason = ref('');
const otherInbox = ref(null);
// #3407 E13: o código de pareamento, para quando o QR Code não chega ou a pessoa prefere digitar no celular.
const pairingCode = ref('');
const showCode = ref(false);
const askingCode = ref(false);
const codeFailed = ref(false);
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
// Esperando a leitura sem QR Code por mais que isto: a tela oferece o código.
const QR_LATE = 20 * 1000;
const waitingScanSince = ref(0);
// O toque que não deu é repetido sozinho: uma vez logo depois, e a cada minuto enquanto o motor não responde.
const RETRY_MS = 5 * 1000;
const ENGINE_RETRY_MS = 60 * 1000;
// 401: a pessoa perdeu a permissão de reconectar ou saiu da caixa (Pundit). 404: o convite foi desfeito.
const NO_ACCESS = [401, 403, 404];
const OUT_OF_TROUBLE = [
  'connected',
  'awaiting_scan',
  'connecting',
  'banned',
  'engine_issue',
  'preparing',
];
const BUSY = ['reconnect_in_progress', 'rebuild_in_progress'];
let retryTimer = null;
let autoRetries = 0;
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

const isQrLate = computed(
  () =>
    status.value === 'awaiting_scan' &&
    !qrDataUrl.value &&
    waitingScanSince.value > 0 &&
    now.value - waitingScanSince.value >= QR_LATE
);
// O código vai para o número da caixa: sem número, não há código.
// O código de pareamento sai para o número da caixa: com outro número, só o QR Code serve.
const canUseCode = computed(
  () =>
    Boolean(inboxNumber.value) &&
    typeof api.requestCode === 'function' &&
    !otherNumber.value
);
const isShowingCode = computed(
  () => showCode.value && Boolean(pairingCode.value)
);

const resetQr = () => {
  qrValue.value = '';
  qrIndex.value = 0;
  qrDataUrl.value = '';
};

const resetCode = () => {
  pairingCode.value = '';
  showCode.value = false;
  codeFailed.value = false;
};

const STATUS_META = {
  code: { key: 'CODE', tone: 'text-n-amber-11 bg-n-amber-3' },
  connected: { key: 'CONNECTED', tone: 'text-n-teal-11 bg-n-teal-3' },
  awaiting_scan: { key: 'AWAITING', tone: 'text-n-amber-11 bg-n-amber-3' },
  connecting: { key: 'CONNECTING', tone: 'text-n-amber-11 bg-n-amber-3' },
  unknown: { key: 'CHECKING', tone: 'text-n-slate-11 bg-n-alpha-2' },
  banned: { key: 'BANNED', tone: 'text-n-ruby-11 bg-n-ruby-3' },
  engine_issue: { key: 'PAUSED', tone: 'text-n-amber-11 bg-n-amber-3' },
  preparing: { key: 'WAITING_IP', tone: 'text-n-amber-11 bg-n-amber-3' },
};
const statusMeta = computed(() => {
  if (isShowingCode.value && status.value === 'awaiting_scan')
    return STATUS_META.code;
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
  if (value === 'awaiting_scan' && status.value !== 'awaiting_scan') {
    waitingScanSince.value = Date.now();
  }
  // O código só vale enquanto a sessão espera a leitura.
  if (value !== 'awaiting_scan') resetCode();
  status.value = value;
};

const SO_A_EQUIPE_LIBERA = ['other_account', 'outside'];
const block = (reason = '', other = null, numero = '') => {
  latestRequest += 1;
  if (numero) inboxPhone.value = numero;
  blockReason.value = reason || '';
  otherInbox.value = other;
  status.value = 'blocked';
  noAnswer.value = false;
  resetQr();
  // #3407 frente D: só a nossa equipe libera o número. A tela continua conferindo, devagar, e mostra o QR Code quando ele for liberado.
  if (!SO_A_EQUIPE_LIBERA.includes(blockReason.value)) stopPolling();
};

const readAnswer = data => {
  setStatus(data.status);
  phone.value = data.phone;
  inboxPhone.value = data.inbox_phone;
  wrongPhone.value = Boolean(data.wrong_phone);
  sessionMissing.value = Boolean(data.session_missing);
  otherPerson.value = data.other_person ?? null;
  ban.value =
    data.status === 'banned'
      ? {
          until: data.banned_until ?? null,
          cause: data.ban_cause ?? null,
          released: Boolean(data.number_released),
        }
      : null;
  if (data.can_change_number !== undefined)
    canChangeNumber.value = Boolean(data.can_change_number);
  askNames.value = data.ask_names ?? [];
  if (data.status === 'banned') {
    sawBan.value = true;
    switchedNumber.value = false;
  }
  // O servidor lembra a escolha: depois de recarregar, o QR Code continua sendo o do outro número.
  if (data.other_number) otherNumber.value = true;
  if (data.same_number) sameNumber.value = true;
  if (otherNumber.value && data.status === 'connected')
    switchedNumber.value = true;
  // Pôs o outro número nesta visita, de propósito: o aviso de "outro número conectado" não vale nas consultas seguintes.
  if (switchedNumber.value) wrongPhone.value = false;
  if (!['awaiting_scan', 'connecting'].includes(data.status)) {
    otherNumber.value = false;
    sameNumber.value = false;
  }
  // A caixa saiu do problema (conectou, mostra o QR Code ou está conectando): a tentativa sozinha para, para nunca desfazer o que
  // deu certo. Voltou a ver a caixa: o aviso de que o pedido falhou também já não vale.
  if (
    OUT_OF_TROUBLE.includes(data.status) ||
    (noAnswer.value && data.status !== 'unknown')
  ) {
    problem.value = '';
    // eslint-disable-next-line no-use-before-define
    clearRetry();
  }
  noAnswer.value = data.status === 'unknown';
  // #3419: quem viu o bloqueio (ou o problema nosso) acabar com a tela aberta também vê o "Pronto".
  if (
    isExpired.value ||
    ['awaiting_scan', 'banned', 'engine_issue'].includes(data.status)
  ) {
    wasOut.value = true;
    neverSeenConnected.value = semDataDeQueda(props.inbox);
  }
};

const poll = async () => {
  latestRequest += 1;
  const request = latestRequest;
  // #3407 frente D: esperando a nossa equipe liberar o número. Um soluço na consulta não tira a pessoa do passo em que está.
  const esperandoEquipe =
    status.value === 'blocked' &&
    SO_A_EQUIPE_LIBERA.includes(blockReason.value);
  pending += 1;
  try {
    const { data } = await api.connection(props.inbox.id);
    if (request !== latestRequest) return;
    if (data.status === 'blocked') {
      block(data.reason, data.other_inbox, data.inbox_phone);
      return;
    }
    if (esperandoEquipe && data.status === 'unknown') return;
    readAnswer(data);
    // Liberado, a sessão costuma ficar parada ou sumir: a tela pede o QR Code sozinha, como prometeu.
    if (esperandoEquipe && (isExpired.value || data.session_missing)) {
      // eslint-disable-next-line no-use-before-define
      reconnect(true);
      return;
    }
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
  } catch (error) {
    if (request !== latestRequest) return;
    if (NO_ACCESS.includes(error?.response?.status)) {
      lostAccess.value = true;
      stopPolling();
      return;
    }
    if (esperandoEquipe) return;
    status.value = 'unknown';
    noAnswer.value = true;
  } finally {
    pending -= 1;
  }
};

// `consultarJa`: depois do toque, a tela consulta na hora. A tentativa sozinha espera o relógio: nunca duas consultas ao mesmo tempo.
const following = async (consultarJa = true) => {
  setStatus('connecting');
  connectingSince.value = Date.now();
  wrongPhone.value = false;
  resetQr();
  startPolling();
  if (consultarJa) await poll();
};

const clearRetry = () => {
  if (retryTimer) clearTimeout(retryTimer);
  retryTimer = null;
};

const reconnect = async (sozinha = false) => {
  clearRetry();
  // Sem ver o estado, a caixa pode estar boa: o servidor confere antes e não desfaz o login dela.
  const onlyIfOut =
    noAnswer.value || sessionMissing.value || problem.value === 'engine';
  const escolhas = {
    ...(onlyIfOut && { onlyIfOut: true }),
    ...(otherNumber.value && { otherNumber: true }),
    ...(sameNumber.value && { sameNumber: true }),
  };
  const opcoes = Object.keys(escolhas).length ? [escolhas] : [];
  isReconnecting.value = true;
  latestRequest += 1;
  try {
    await api.reconnect(props.inbox.id, ...opcoes);
    noAnswer.value = false;
    problem.value = '';
    autoRetries = 0;
    await following(!sozinha);
  } catch (error) {
    const code = error?.response?.data?.error;
    if (NO_ACCESS.includes(error?.response?.status)) {
      lostAccess.value = true;
      stopPolling();
    } else if (code === 'connector_mismatch')
      block(error.response.data.reason, error.response.data.other_inbox);
    // Ao membro, o servidor recusa a caixa que já está conectada: é só mostrar.
    else if (code === 'already_connected') await poll();
    // Alguém já está conectando (ou refazendo) esta caixa: a tela acompanha o mesmo pedido.
    else if (BUSY.includes(code)) {
      problem.value = '';
      await following(!sozinha);
    } else if (code !== 'engine_unavailable' && autoRetries < 1) {
      autoRetries += 1;
      // eslint-disable-next-line no-use-before-define
      retryTimer = setTimeout(retryAlone, RETRY_MS);
    } else {
      // Daqui em diante, a tela continua tentando sozinha a cada minuto e diz de quem é o problema.
      const cause = code === 'engine_unavailable' ? 'engine' : 'failed';
      if (problem.value !== cause) problemSince.value = Date.now();
      problem.value = cause;
      // eslint-disable-next-line no-use-before-define
      retryTimer = setTimeout(retryAlone, ENGINE_RETRY_MS);
    }
  } finally {
    isReconnecting.value = false;
  }
};

function retryAlone() {
  retryTimer = null;
  if (!left) reconnect(true);
}

// Toque da pessoa: a contagem das tentativas sozinhas recomeça.
const tapReconnect = () => {
  autoRetries = 0;
  reconnect();
};

const connectOtherNumber = () => {
  otherNumber.value = true;
  sawBan.value = false;
  tapReconnect();
};

const connectSameNumber = () => {
  sameNumber.value = true;
  tapReconnect();
};

// Desistiu do QR Code na caixa bloqueada (do outro número, ou do próprio): volta a explicação do bloqueio, que agora diz que o
// número bloqueado não volta sozinho. Se o pedido não chegar, a próxima consulta diz onde a caixa está.
const cancelChoice = async () => {
  const antes = { outro: otherNumber.value, mesmo: sameNumber.value };
  otherNumber.value = false;
  sameNumber.value = false;
  resetQr();
  try {
    await api.reconnect(props.inbox.id, { cancelOtherNumber: true });
  } catch {
    otherNumber.value = antes.outro;
    sameNumber.value = antes.mesmo;
  } finally {
    await poll();
  }
};

const stuckAlone = computed(
  () =>
    stuckRestarts.value >= 2 &&
    !qrDataUrl.value &&
    ['connecting', 'awaiting_scan'].includes(status.value)
);
// Com o código já lido, recomeçar desfaria a leitura: só a pessoa decide, depois de 90 s.
const stalled = computed(
  () => (isTakingTooLong.value && isFinishing.value) || stuckAlone.value
);

const helpToo = computed(
  () => problem.value && now.value - problemSince.value >= HELP_AFTER
);

watch([isTakingTooLong, isQrLate], ([longo, qrLate]) => {
  const preso = (longo && !isFinishing.value) || (qrLate && !canUseCode.value);
  // Outra pessoa está conectando: recomeçar seria atravessar a reconexão dela.
  if (!preso || otherPerson.value !== null) return;
  stuckRestarts.value += 1;
  reconnect(true);
});
watch([qrDataUrl, connected], ([qr, ok]) => {
  if (qr || ok) stuckRestarts.value = 0;
});

const requestCode = async () => {
  askingCode.value = true;
  codeFailed.value = false;
  try {
    const { data } = await api.requestCode(props.inbox.id);
    pairingCode.value = data.code || '';
    showCode.value = Boolean(pairingCode.value);
    codeFailed.value = !pairingCode.value;
  } catch (error) {
    if (NO_ACCESS.includes(error?.response?.status)) {
      lostAccess.value = true;
      stopPolling();
    } else codeFailed.value = true;
  } finally {
    askingCode.value = false;
  }
};

// Quem gerencia vai direto à conexão da outra caixa. Convidado e membro talvez nem vejam aquela caixa: para eles, o texto diz a quem pedir.
const canOpenOther = computed(() => !props.api && Boolean(otherInbox.value));
const openOther = () =>
  router.push({
    name: 'settings_inbox_show',
    params: {
      accountId: route.params.accountId,
      inboxId: otherInbox.value.id,
      tab: 'connection',
    },
  });
const tryAgainBlocked = () => {
  status.value = 'unknown';
  tapReconnect();
};

const goHome = () =>
  router.push({
    name: 'home',
    params: { accountId: route.params.accountId },
  });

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
  clearRetry();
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
            v-if="!isExpired && !isBlocked && !lostAccess"
            class="inline-flex items-center gap-1 px-2 py-0.5 text-xs font-medium rounded-md"
            :class="statusMeta.tone"
          >
            <span class="rounded-full size-1.5 bg-current" />
            {{ tk(`STATUS.${statusMeta.key}`) }}
          </span>
        </div>
      </div>

      <!-- #3407 E18: o convite foi desfeito, ou a pessoa saiu da caixa, com a tela aberta. Acabou aqui: diz quem resolve. -->
      <div
        v-if="lostAccess"
        role="alert"
        data-conexao="sem-acesso"
        class="flex flex-col items-center gap-3 px-4 py-8 text-center border rounded-lg border-n-weak"
      >
        <span class="size-8 text-n-slate-10 i-lucide-lock" />
        <p class="mb-0 text-base font-medium text-n-slate-12">
          {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.SEM_ACESSO') }}
        </p>
        <p class="max-w-md mb-0 text-sm text-n-slate-12">
          {{
            t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.SEM_ACESSO_AJUDA', {
              caixa: inbox.name,
            })
          }}
        </p>
        <NextButton
          class="min-h-11"
          :label="t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.VOLTAR')"
          @click="goHome"
        />
      </div>

      <!-- Quem gerencia e quem recebeu convite podem trocar o número da caixa: o sistema só avisa, e a pessoa escolhe. -->
      <div
        v-else-if="connected && wrongPhone"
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
          v-if="problem === 'failed'"
          role="alert"
          class="max-w-md mb-0 text-sm font-medium text-n-ruby-11"
        >
          {{
            t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.NAO_DEU', {
              caixa: inbox.name,
            })
          }}
        </p>
        <NextButton
          :is-loading="isReconnecting"
          class="min-h-11 !text-n-slate-12 !outline-n-slate-9"
          color="slate"
          variant="outline"
          :label="t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.CONECTAR_CERTO')"
          @click="tapReconnect"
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
            <template v-if="switchedNumber">
              {{
                t('CONVERSA_CANAL.WHATSAPP_BLOQUEADO.PRONTO_OUTRO', {
                  numero: connectedNumber,
                })
              }}
            </template>
            <template v-else-if="sawBan">
              {{ t('CONVERSA_CANAL.WHATSAPP_BLOQUEADO.PRONTO_TITULO') }}
            </template>
            <template v-else>
              {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.PRONTO') }}
            </template>
          </p>
          <p class="max-w-md mb-0 text-sm text-n-slate-11">
            <template v-if="switchedNumber">
              {{ t('CONVERSA_CANAL.WHATSAPP_BLOQUEADO.PRONTO_OUTRO_AJUDA') }}
            </template>
            <template v-else-if="sawBan">
              {{ t('CONVERSA_CANAL.WHATSAPP_BLOQUEADO.PRONTO') }}
            </template>
            <template v-else>
              {{
                neverSeenConnected
                  ? t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.PRONTO_PRIMEIRA')
                  : t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.PRONTO_AJUDA')
              }}
            </template>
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

      <!-- #3419: o WhatsApp bloqueou o número. QR Code não resolve: a tela diz até quando e o que dá para fazer. -->
      <BloqueioDoWhatsapp
        v-else-if="ban"
        :ate="ban.until"
        :causa="ban.cause"
        :numero="inboxNumber"
        :liberado="ban.released"
        :pode-trocar="canChangeNumber"
        :a-quem="askNames"
        :trocando="isReconnecting"
        @trocar="connectOtherNumber"
        @antigo="connectSameNumber"
      />

      <!-- #3419: a conexão parou por um problema do nosso lado (o motor precisa de ajuste). Nada a fazer: volta sozinha. -->
      <div
        v-else-if="status === 'engine_issue'"
        role="status"
        data-conexao="nosso-lado"
        class="flex flex-col items-center gap-3 px-4 py-8 text-center border rounded-lg border-n-weak"
      >
        <span class="size-8 text-n-slate-10 i-lucide-wrench" />
        <p class="mb-0 text-base font-medium text-n-slate-12">
          {{ t('CONVERSA_CANAL.WHATSAPP_BLOQUEADO.NOSSO_LADO.TITULO') }}
        </p>
        <p class="max-w-md mb-0 text-sm text-n-slate-12">
          {{ t('CONVERSA_CANAL.WHATSAPP_BLOQUEADO.NOSSO_LADO.AJUDA') }}
        </p>
        <p class="max-w-md mb-0 text-sm text-n-slate-12">
          {{ t('CONVERSA_CANAL.WHATSAPP_BLOQUEADO.NOSSO_LADO.CELULAR') }}
        </p>
        <p class="max-w-md mb-0 text-sm text-n-slate-12">
          {{
            t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.AJUDA_SE_QUISER', {
              caixa: inbox.name,
            })
          }}
        </p>
        <p class="mb-0 text-sm text-n-slate-11">
          {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.CONVERSAS_CONTINUAM') }}
        </p>
      </div>

      <!-- #3451: a caixa já existe, e a conexão espera o IP próprio do número. Nada a fazer: a tela muda sozinha. Espera de horas:
           ícone parado (não gira), o que fazer até lá e com quem falar. -->
      <div
        v-else-if="status === 'preparing'"
        role="status"
        data-conexao="preparando"
        class="flex flex-col items-center gap-3 px-4 py-8 text-center border rounded-lg border-n-weak"
      >
        <span
          class="i-lucide-clock-3 size-8 text-n-slate-10"
          aria-hidden="true"
        />
        <p class="mb-0 text-base font-medium text-n-slate-12">
          {{ tk('WAITING_IP.TITLE') }}
        </p>
        <p class="max-w-md mb-0 text-sm text-n-slate-12">
          {{ tk('WAITING_IP.HELP') }}
        </p>
        <p class="max-w-md mb-0 text-sm text-n-slate-12">
          {{ tk('WAITING_IP.TEAM') }}
        </p>
        <p class="max-w-md mb-0 text-sm text-n-slate-12">
          {{ t('CONVERSA_CANAL.WHATSAPP_BLOQUEADO.NOSSO_LADO.CELULAR') }}
        </p>
        <p class="max-w-md mb-0 text-sm text-n-slate-11">
          {{
            t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.AJUDA_SE_QUISER', {
              caixa: inbox.name,
            })
          }}
        </p>
      </div>

      <!-- #3407 E14: quem gerencia já está conectando. O membro acompanha o mesmo pedido, sem botão. -->
      <div
        v-else-if="otherPerson !== null"
        role="status"
        data-conexao="outra-pessoa"
        class="flex flex-col items-center gap-3 px-4 py-8 text-center border rounded-lg border-n-weak"
      >
        <span
          class="i-lucide-loader-circle animate-spin motion-reduce:animate-none size-8 text-n-slate-10"
        />
        <p class="mb-0 text-base font-medium text-n-slate-12">
          {{
            otherPerson
              ? t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.OUTRA_PESSOA', {
                  nome: otherPerson,
                })
              : t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.OUTRA_PESSOA_SEM_NOME')
          }}
        </p>
        <p class="max-w-md mb-0 text-sm text-n-slate-12">
          {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.OUTRA_PESSOA_AJUDA') }}
        </p>
      </div>

      <!-- #3407 E11: o motor não respondeu ao toque. A tela tenta sozinha a cada minuto e diz de quem é o problema. -->
      <div
        v-else-if="problem === 'engine'"
        role="status"
        data-conexao="motor-fora"
        class="flex flex-col items-center gap-3 px-4 py-8 text-center border rounded-lg border-n-weak"
      >
        <span class="size-8 text-n-slate-10 i-lucide-cloud-off" />
        <p class="mb-0 text-base font-medium text-n-slate-12">
          {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.MOTOR_FORA') }}
        </p>
        <p class="max-w-md mb-0 text-sm text-n-slate-12">
          {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.MOTOR_FORA_AJUDA') }}
        </p>
        <p v-if="helpToo" class="max-w-md mb-0 text-sm text-n-slate-12">
          {{
            t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.AJUDA_SE_QUISER', {
              caixa: inbox.name,
            })
          }}
        </p>
        <p class="mb-0 text-sm text-n-slate-11">
          {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.CONVERSAS_CONTINUAM') }}
        </p>
      </div>

      <!-- #3407: o toque não deu, nem repetido sozinho. A tela continua tentando a cada minuto; o botão fica em segundo plano. -->
      <div
        v-else-if="problem === 'failed'"
        role="status"
        data-conexao="nao-deu"
        class="flex flex-col items-center gap-3 px-4 py-8 text-center border rounded-lg border-n-weak"
      >
        <span class="size-8 text-n-amber-11 i-lucide-triangle-alert" />
        <p class="mb-0 text-base font-medium text-n-slate-12">
          {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.NAO_DEU_TITULO') }}
        </p>
        <p class="max-w-md mb-0 text-sm text-n-slate-12">
          {{
            t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.NAO_DEU_AJUDA', {
              caixa: inbox.name,
            })
          }}
        </p>
        <NextButton
          :is-loading="isReconnecting"
          class="min-h-11"
          color="slate"
          variant="outline"
          :label="t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.TENTAR_AGORA')"
          @click="tapReconnect"
        />
        <p class="mb-0 text-sm text-n-slate-11">
          {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.CONVERSAS_CONTINUAM') }}
        </p>
      </div>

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
        <NextButton
          :is-loading="isReconnecting"
          class="min-h-11"
          :label="t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.MOSTRAR_OUTRO')"
          @click="tapReconnect"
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
          @click="tapReconnect"
        />
        <p class="mb-0 text-sm text-n-slate-11">
          {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.CONVERSAS_CONTINUAM') }}
        </p>
      </div>

      <div
        v-else-if="isBlocked"
        role="alert"
        :data-conexao="blockReason ? `numero-${blockReason}` : 'nao-confere'"
        class="flex flex-col items-center gap-3 px-4 py-8 text-center border rounded-lg border-n-weak"
      >
        <span class="size-8 text-n-amber-11 i-lucide-triangle-alert" />
        <template v-if="blockReason === 'same_account' && otherInbox">
          <p class="mb-0 text-base font-medium text-n-slate-12">
            {{
              t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.NUMERO_OUTRA_CAIXA', {
                outra: otherInbox.name,
              })
            }}
          </p>
          <p class="max-w-md mb-0 text-sm text-n-slate-12">
            {{
              canOpenOther
                ? t(
                    'CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.NUMERO_OUTRA_CAIXA_AJUDA',
                    { outra: otherInbox.name }
                  )
                : t(
                    'CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.NUMERO_OUTRA_CAIXA_PEDIR',
                    { outra: otherInbox.name }
                  )
            }}
          </p>
          <NextButton
            v-if="canOpenOther"
            class="min-h-11"
            :label="
              t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.ABRIR_OUTRA_CAIXA', {
                outra: otherInbox.name,
              })
            "
            @click="openOther"
          />
        </template>
        <template v-else-if="blockReason === 'other_account'">
          <p class="mb-0 text-base font-medium text-n-slate-12">
            {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.NUMERO_OUTRA_CONTA') }}
          </p>
          <p class="max-w-md mb-0 text-sm text-n-slate-12">
            {{
              t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.NUMERO_OUTRA_CONTA_AJUDA')
            }}
          </p>
          <PedirAjudaPorEmail
            caso="other_account"
            :numero="inboxPhone || inbox.waha_phone_number"
            :caixa="inbox"
            :label="t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.PEDIR_AJUDA')"
            centrado
          >
            <NextButton
              :is-loading="isReconnecting"
              class="min-h-11"
              :label="t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.JA_APAGUEI')"
              @click="tryAgainBlocked"
            />
            <template #depois>
              <p class="max-w-md mb-0 text-sm text-n-slate-11">
                {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.CONFERE_SOZINHA') }}
              </p>
            </template>
          </PedirAjudaPorEmail>
        </template>
        <template v-else-if="blockReason === 'outside'">
          <p class="mb-0 text-base font-medium text-n-slate-12">
            {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.NUMERO_OUTRO_SISTEMA') }}
          </p>
          <p class="max-w-md mb-0 text-sm text-n-slate-12">
            {{
              t(
                'CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.NUMERO_OUTRO_SISTEMA_AJUDA'
              )
            }}
          </p>
          <PedirAjudaPorEmail
            caso="outside"
            :numero="inboxPhone || inbox.waha_phone_number"
            :caixa="inbox"
            :label="t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.PEDIR_AJUDA')"
            principal
            centrado
          >
            <template #depois>
              <p class="max-w-md mb-0 text-sm text-n-slate-11">
                {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.CONFERE_SOZINHA') }}
              </p>
            </template>
          </PedirAjudaPorEmail>
        </template>
        <template v-else>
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
        </template>
      </div>

      <div
        v-else-if="noAnswer"
        class="flex flex-col items-center gap-3 px-4 py-8 text-center border rounded-lg border-n-weak"
      >
        <span class="size-8 text-n-slate-10 i-lucide-cloud-off" />
        <p class="mb-0 text-base font-medium text-n-slate-12">
          {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.SEM_RESPOSTA') }}
        </p>
        <p class="max-w-md mb-0 text-sm text-n-slate-12">
          {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.SEM_RESPOSTA_AJUDA') }}
        </p>
        <NextButton
          :is-loading="isReconnecting"
          class="min-h-11"
          :label="t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.MOSTRAR_QR')"
          @click="tapReconnect"
        />
      </div>

      <!-- #3407 E13: o código de pareamento, digitado no celular do número da caixa. Só aquele número consegue usar. -->
      <div
        v-else-if="isShowingCode && status === 'awaiting_scan'"
        data-conexao="codigo"
        class="flex flex-col items-center gap-3 px-4 py-6 text-center border rounded-lg border-n-weak"
      >
        <p class="mb-0 text-base font-medium text-n-slate-12">
          {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.CODIGO_TITULO') }}
        </p>
        <p
          data-pairing-code
          role="status"
          class="mb-0 font-mono text-3xl font-semibold tracking-widest text-n-slate-12"
        >
          {{ pairingCode }}
        </p>
        <ol
          class="max-w-md mb-0 text-sm leading-6 text-start list-decimal ps-5 text-n-slate-12"
        >
          <li>
            {{
              t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.NO_CELULAR', {
                numero: inboxNumber,
              })
            }}
          </li>
          <li>
            {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.CODIGO_PASSO_ABRIR') }}
          </li>
          <li>
            {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.CODIGO_PASSO_DIGITAR') }}
          </li>
        </ol>
        <div class="flex flex-col w-full gap-2 sm:flex-row sm:justify-center">
          <NextButton
            class="min-h-11"
            icon="i-lucide-rotate-ccw"
            color="slate"
            variant="outline"
            :is-loading="askingCode"
            :label="t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.OUTRO_CODIGO')"
            @click="requestCode"
          />
          <NextButton
            class="min-h-11"
            icon="i-lucide-qr-code"
            color="slate"
            variant="outline"
            :label="t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.VOLTAR_AO_QR')"
            @click="showCode = false"
          />
        </div>
      </div>

      <!-- #3407 E13: o QR Code não chegou. O código resolve sem ele; sem número na caixa, só pedir outro. -->
      <div
        v-else-if="(isQrLate && canUseCode) || (stuckAlone && !canUseCode)"
        data-conexao="qr-demorando"
        class="flex flex-col items-center gap-3 px-4 py-8 text-center border rounded-lg border-n-weak"
      >
        <span class="size-8 text-n-amber-11 i-lucide-hourglass" />
        <p class="mb-0 text-base font-medium text-n-slate-12">
          {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.QR_DEMORANDO') }}
        </p>
        <p v-if="!codeFailed" class="max-w-md mb-0 text-sm text-n-slate-12">
          {{
            canUseCode
              ? t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.QR_DEMORANDO_CODIGO')
              : t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.QR_DEMORANDO_AJUDA', {
                  caixa: inbox.name,
                })
          }}
        </p>
        <p
          v-if="codeFailed"
          role="alert"
          class="max-w-md mb-0 text-sm font-medium text-n-ruby-11"
        >
          <span class="md:hidden">{{
            t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.CODIGO_NAO_DEU_CELULAR')
          }}</span>
          <span class="hidden md:inline">
            {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.CODIGO_NAO_DEU') }}
          </span>
        </p>
        <div class="flex flex-col w-full gap-2 sm:flex-row sm:justify-center">
          <NextButton
            v-if="canUseCode && !codeFailed"
            class="min-h-11"
            icon="i-lucide-keyboard"
            :is-loading="askingCode"
            :label="t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.USAR_CODIGO')"
            @click="requestCode"
          />
          <NextButton
            class="min-h-11"
            :is-loading="isReconnecting"
            icon="i-lucide-refresh-cw"
            :color="canUseCode && !codeFailed ? 'slate' : 'blue'"
            :variant="canUseCode && !codeFailed ? 'outline' : 'solid'"
            :label="t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.MOSTRAR_OUTRO')"
            @click="tapReconnect"
          />
        </div>
      </div>

      <div
        v-else-if="!qrDataUrl || isFinishing"
        class="flex flex-col items-center gap-3 px-4 py-8 text-center border rounded-lg border-n-weak"
      >
        <span
          v-if="stalled"
          class="size-8 text-n-amber-11 i-lucide-hourglass"
        />
        <span
          v-else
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
              stalled
                ? t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.DEMORANDO_AJUDA')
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
              stalled
                ? t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.DEMORANDO_SOZINHO', {
                    caixa: inbox.name,
                  })
                : t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.PREPARANDO_AJUDA')
            }}
          </p>
        </template>
        <div
          v-if="stalled"
          class="flex flex-col w-full sm:flex-row sm:justify-center"
        >
          <NextButton
            :is-loading="isReconnecting"
            class="min-h-11"
            icon="i-lucide-refresh-cw"
            :label="t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.RECOMECAR')"
            @click="tapReconnect"
          />
        </div>
      </div>

      <div
        v-else
        class="flex flex-col items-center gap-3 px-4 py-6 text-center border rounded-lg border-n-weak"
      >
        <p class="mb-0 text-base font-medium text-n-slate-12">
          {{
            otherNumber
              ? t('CONVERSA_CANAL.WHATSAPP_BLOQUEADO.APONTE_OUTRO')
              : t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.APONTE')
          }}
        </p>
        <AvisoMesmoCelular
          :caixa="inbox.name"
          :com-codigo="canUseCode && !codeFailed"
          :outro-numero="otherNumber"
        />
        <!-- No celular, o código é o caminho de quem está no mesmo aparelho: vem logo abaixo do aviso, como botão principal. -->
        <div v-if="canUseCode && !codeFailed" class="w-full md:hidden">
          <NextButton
            class="w-full min-h-11"
            icon="i-lucide-keyboard"
            :is-loading="askingCode"
            :label="t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.USAR_CODIGO')"
            @click="requestCode"
          />
        </div>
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
            <template v-if="otherNumber">
              {{ t('CONVERSA_CANAL.WHATSAPP_BLOQUEADO.NO_CELULAR_OUTRO') }}
            </template>
            <template v-else>
              {{
                inboxNumber
                  ? t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.NO_CELULAR', {
                      numero: inboxNumber,
                    })
                  : t(
                      'CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.NO_CELULAR_SEM_NUMERO'
                    )
              }}
            </template>
          </li>
          <li>{{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.TOQUE_EM') }}</li>
          <li>
            {{ t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.CONECTAR_APARELHO') }}
          </li>
        </ol>
        <p class="mb-0 text-sm text-n-slate-11">{{ tk('HINT') }}</p>
        <p
          v-if="codeFailed"
          role="alert"
          class="max-w-md mb-0 text-sm font-medium text-n-ruby-11"
        >
          <span class="md:hidden">{{
            t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.CODIGO_NAO_DEU_CELULAR')
          }}</span>
          <span class="hidden md:inline">
            {{
              t(
                'CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.CODIGO_NAO_DEU_COMPUTADOR'
              )
            }}
          </span>
        </p>
        <div class="flex flex-col w-full gap-2 sm:flex-row sm:justify-center">
          <div v-if="canUseCode && !codeFailed" class="hidden md:block">
            <NextButton
              class="min-h-11"
              icon="i-lucide-keyboard"
              color="slate"
              variant="outline"
              :is-loading="askingCode"
              :label="t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.USAR_CODIGO')"
              @click="requestCode"
            />
          </div>
          <NextButton
            class="min-h-11"
            :is-loading="isReconnecting"
            icon="i-lucide-refresh-cw"
            color="slate"
            variant="outline"
            :label="t('CONVERSA_CANAL.WHATSAPP_CAIU.CONEXAO.MOSTRAR_OUTRO')"
            @click="tapReconnect"
          />
          <NextButton
            v-if="otherNumber || sameNumber"
            class="min-h-11"
            icon="i-lucide-chevron-left"
            color="slate"
            variant="outline"
            :label="
              otherNumber
                ? t('CONVERSA_CANAL.WHATSAPP_BLOQUEADO.DESISTIR')
                : t('CONVERSA_CANAL.WHATSAPP_BLOQUEADO.CANCELAR')
            "
            @click="cancelChoice"
          />
        </div>
      </div>
    </div>
  </div>
</template>
