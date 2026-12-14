// #3669 — a conexão do celular que responde depois de 24 horas (WhatsApp Híbrido, chat#1067): o estado, o QR Code, as
// consultas e os pedidos ao servidor. Saiu da aba "WhatsApp API" (WhatsappHybridPage.vue) sem mudar nada, para a parte
// "Depois de 24 horas" da tela nova usar a mesma lógica com o desenho dela.
import { ref, computed, watch, onMounted, onBeforeUnmount } from 'vue';
import QRCode from 'qrcode';
import { useAlert } from 'dashboard/composables';
import WhatsappHybridAPI from 'dashboard/api/whatsappHybrid';
import { qrSecondsLeft, formatSeconds } from 'dashboard/helper/wahaQrWindow';
import { stoppedKeyFor, statusKeyFor, phaseFor } from './whatsappHybridState';

const QR_POLL_MS = 3000;
// O mesmo tempo da tela de conexão da caixa comum (#3407 frente C): passado isso, a tela continua tentando e mostra também a Ajuda.
export const HELP_AFTER = 10 * 60 * 1000;
const CONNECTED_POLL_TICKS = 10;
const HIDDEN_POLL_TICKS = 4;

// Pedido que pegou o servidor do WhatsApp sem resposta (#3407): a tela o faz sozinha quando ele voltar, se a aba ainda estiver
// num ponto em que o pedido faz sentido. Conectar cria a conexão antes de o servidor falhar: ela volta como desconectada. Novo QR
// Code pedido no meio do pareamento não se repete: a sessão pode estar conectando com o celular que acabou de ler o QR Code.
const STILL_MAKES_SENSE = {
  not_connected: ['not_connected', 'stopped'],
  stopped: ['stopped'],
  wrong_number: ['wrong_number', 'stopped'],
  paused: ['paused'],
};
const isEngineDown = error =>
  error?.response?.data?.error === 'engine_unavailable';

// Conexão pausada religando (#1487): o servidor pede outra tentativa em alguns segundos. A tela tenta sozinha (#3407), e o
// aviso só aparece se ela ainda não tiver voltado depois disso.
const WAKING_WAIT_MS = 3000;
const WAKING_TRIES = 5;
const isWaking = error => error?.response?.data?.error === 'waking';

// `inbox`: a caixa oficial. `tk(chave)`: o texto do aviso que some, quando um pedido não passa. `aoMudar(dados)`: cada resposta
// do servidor, para quem mostra o estado em outro lugar (o topo da tela nova).
export const useCelularDe24h = ({ inbox, tk, aoMudar = () => {} }) => {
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
    aoMudar(data);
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

  let waiting = null;
  let leaving = false;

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
      const { data } = await WhatsappHybridAPI.show(inbox.id);
      await apply(data);
      continueWaiting(data);
    } catch (error) {
      state.value = {
        status: 'unavailable',
        noAnswer: isEngineDown(error),
        resuming: waiting?.kind,
      };
      aoMudar(state.value);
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
  // novo QR Code) termina num QR Code que a pessoa precisa ler. Devolve se o pedido passou.
  let emCurso = Promise.resolve(false);
  const executar = async (action, errorKey, again, kind) => {
    const from = phase.value;
    try {
      const response = await action();
      if (response?.data?.status) await apply(response.data);
      return true;
    } catch (error) {
      if (again && isEngineDown(error)) {
        waiting = { again, from, kind };
        state.value = { status: 'unavailable', noAnswer: true, resuming: kind };
      } else if (errorKey) {
        useAlert(
          tk(typeof errorKey === 'function' ? errorKey(error) : errorKey)
        );
      }
      return false;
    } finally {
      isBusy.value = false;
    }
  };
  const run = (action, errorKey, again = null, kind = 'QR') => {
    if (isBusy.value) return Promise.resolve(false);
    isBusy.value = true;
    emCurso = executar(action, errorKey, again, kind);
    return emCurso;
  };
  // #3669: salvar, pausar e retomar esperam o pedido em curso em vez de desistir (dois toques seguidos na parte nova não
  // viram "não salvou"). Conectar e novo QR Code continuam recusando o segundo toque.
  const runNaVez = async (...args) => {
    while (isBusy.value) await emCurso; // eslint-disable-line no-await-in-loop
    return run(...args);
  };

  const connect = () =>
    run(() => WhatsappHybridAPI.connect(inbox.id), 'ERRORS.CONNECT', connect);

  const requestCode = () =>
    run(async () => {
      const { data } = await WhatsappHybridAPI.requestCode(inbox.id);
      pairingCode.value = data.code;
    }, 'ERRORS.CODE');

  let waitTimer = null;
  const reconnectErrorKey = error =>
    isWaking(error) ? 'ERRORS.WAKING' : 'ERRORS.CONNECT';

  const askReconnect = async (tries = WAKING_TRIES) => {
    try {
      await WhatsappHybridAPI.reconnect(inbox.id);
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

  // `semAviso`: quem chamou mostra o erro na própria tela (a parte nova), sem o aviso que some.
  const save = (settings, { semAviso = false } = {}) =>
    runNaVez(
      () => WhatsappHybridAPI.updateSettings(inbox.id, settings),
      semAviso ? null : 'ERRORS.SAVE'
    );

  const pause = ({ semAviso = false } = {}) =>
    runNaVez(
      () => WhatsappHybridAPI.pause(inbox.id),
      semAviso ? null : 'ERRORS.PAUSE'
    );

  // Retomar religa sem QR; se o WhatsApp tiver desvinculado o aparelho, a resposta já traz o QR.
  const resume = () =>
    runNaVez(
      () => WhatsappHybridAPI.resume(inbox.id),
      'ERRORS.RESUME',
      resume,
      'RESUME'
    );

  // #3451: desistir da espera pelo IP diz que deu certo; a tela seguinte só mostra "Não conectado".
  const disconnect = () =>
    run(async () => {
      const gaveUp = phase.value === 'preparing';
      await WhatsappHybridAPI.disconnect(inbox.id);
      await load();
      if (gaveUp) useAlert(tk('GIVE_UP.DONE'));
    }, 'ERRORS.DISCONNECT');

  // Pareando: consulta a cada 3 s. Conectado: a cada 30 s, para a tela mostrar na hora se o celular desconectar (o servidor
  // também revalida antes de cada envio). Cada consulta prende uma linha do servidor enquanto o motor não responde: nunca duas ao
  // mesmo tempo. Com a aba escondida, só pareando e a cada 12 s: o tempo que resta depende de ver cada QR Code.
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

  return {
    state,
    phase,
    connected,
    paused,
    stoppedKey,
    statusKey,
    hasConnection,
    helpToo,
    unavailableSince,
    now,
    qrDataUrl,
    qrIndex,
    pairingCode,
    timeLeft,
    isBusy,
    retrying,
    load,
    retry,
    connect,
    requestCode,
    reconnect,
    save,
    pause,
    resume,
    disconnect,
  };
};
