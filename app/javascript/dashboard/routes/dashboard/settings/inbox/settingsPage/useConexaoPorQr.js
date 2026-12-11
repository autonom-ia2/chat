// #3651 — a conexão do WhatsApp do celular por QR Code: o estado da sessão, o QR Code que se renova, o código para digitar,
// as tentativas sozinhas e cada motivo de não conectar. Saiu da aba Conexão (ConnectionPage.vue) sem mudar nada, para a
// jornada nova de Adicionar canal (canais/conectar) usar a mesma lógica com o desenho dela.
import { ref, computed, watch, onMounted, onBeforeUnmount } from 'vue';
import { useRouter, useRoute } from 'vue-router';
import QRCode from 'qrcode';
import WahaInboxAPI from 'dashboard/api/wahaInbox';
import { semDataDeQueda } from 'dashboard/components-next/conversa-canal/faixa-whatsapp/useWhatsappCaido';
import {
  soDigitosDoTelefone,
  telefoneLegivel,
} from 'dashboard/components-next/conversa-canal/mais/telefoneDoPais';
import { qrSecondsLeft, formatSeconds } from 'dashboard/helper/wahaQrWindow';

// `props`: as props de quem usa, com `inbox` (a caixa) e `api` (quem recebeu convite e o membro da caixa trazem a deles).
export const useConexaoPorQr = props => {
  const router = useRouter();
  const route = useRoute();
  const api = props.api || WahaInboxAPI;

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
      qrDataUrl.value = await QRCode.toDataURL(value, {
        width: 240,
        margin: 1,
      });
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
    const preso =
      (longo && !isFinishing.value) || (qrLate && !canUseCode.value);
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

  return {
    status,
    connectedNumber,
    inboxNumber,
    inboxPhone,
    isExpired,
    isStopped,
    isBlocked,
    isFinishing,
    lostAccess,
    statusMeta,
    connected,
    wrongPhone,
    problem,
    helpToo,
    isReconnecting,
    choosing,
    noAnswer,
    wasOut,
    switchedNumber,
    sawBan,
    neverSeenConnected,
    ban,
    canChangeNumber,
    askNames,
    otherPerson,
    blockReason,
    otherInbox,
    canOpenOther,
    isShowingCode,
    pairingCode,
    askingCode,
    showCode,
    isQrLate,
    canUseCode,
    stuckAlone,
    stalled,
    codeFailed,
    qrDataUrl,
    otherNumber,
    sameNumber,
    timeLeft,
    tapReconnect,
    connectOtherNumber,
    connectSameNumber,
    cancelChoice,
    requestCode,
    openOther,
    tryAgainBlocked,
    goHome,
    openConversations,
  };
};
