<script setup>
// #3669 — a parte "Depois de 24 horas" da tela nova do canal (telas 21 e 30 a 48 do esboço): o celular deste número que
// responde quem escreveu há mais de 24 horas (WhatsApp Híbrido, chat#1067). A lógica é a mesma da aba antiga
// (useCelularDe24h); o desenho é o da parte. Cada resposta do servidor sobe em `estado`, para o topo da tela avisar
// quando o celular cai.
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute } from 'vue-router';
import { parsePhoneNumberFromString } from 'libphonenumber-js';
import AvisoDaJornada from '../../../canais/conectar/AvisoDaJornada.vue';
import BotaoDaJornada from '../../../canais/conectar/BotaoDaJornada.vue';
import PedirAjudaAEquipe from '../../../canais/conectar/PedirAjudaAEquipe.vue';
import {
  useCelularDe24h,
  HELP_AFTER,
} from '../../../settingsPage/useCelularDe24h';
import {
  phoneLabel,
  ROUTING_ORIGINS,
  enabledOriginsFor,
} from '../../../settingsPage/whatsappHybridState';
import LigacoesDaCaixa from '../../../settingsPage/waha/LigacoesDaCaixa.vue';
import CartaoDaParte from '../CartaoDaParte.vue';
import ConectarCelular from './ConectarCelular.vue';
import QrDoCelular from './QrDoCelular.vue';
import CelularLigado from './CelularLigado.vue';
import FaltaAceite from './FaltaAceite.vue';
import AvisosDoCelular from './AvisosDoCelular.vue';
import OQuePodeSair from './OQuePodeSair.vue';
import RitmoDoCelular from './RitmoDoCelular.vue';
import UltimosSeteDias from './UltimosSeteDias.vue';
import DesconectarCelular from './DesconectarCelular.vue';
import DesistirDoPreparo from './DesistirDoPreparo.vue';
import BotaoAjustar from './BotaoAjustar.vue';
import PecaAQuemMuda from './PecaAQuemMuda.vue';
import { useSoPodeVerOCanal } from './soPodeVerOCanal';

const props = defineProps({
  inbox: { type: Object, required: true },
});
const emit = defineEmits(['estado']);

// O QR Code se renova sozinho até 3 vezes; depois, só com a pessoa pedindo (o WhatsApp trava quem pede QR demais).
const RENOVACOES = 3;

const { t } = useI18n();
const route = useRoute();
// Régua de 11/12: na frente, o estado e a chave; o que sai, o ritmo e os números ficam recolhidos em "Ajustar".
const ajustesAbertos = ref(false);
// Quem só pode ver (#3791) lê a parte inteira sem nada que mude: o resumo em "Ajustar" (que não abre para ela), nenhum
// botão de conectar, desistir ou confirmar, nem o QR Code, e lê a quem pedir no lugar deles. Pedir ajuda, Tentar agora e
// Ver os últimos 7 dias continuam para ela.
const soPodeVer = useSoPodeVerOCanal();
const seteDiasAbertos = ref(false);
// eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
const tk = chave => t(`INBOX_MGMT.WHATSAPP_HYBRID.${chave}`);

const {
  state,
  phase,
  stoppedKey,
  helpToo,
  now,
  qrDataUrl,
  pairingCode,
  timeLeft,
  isBusy,
  retrying,
  retry,
  connect,
  requestCode,
  reconnect,
  save,
  resume,
  disconnect,
} = useCelularDe24h({
  inbox: props.inbox,
  tk,
  aoMudar: dados => emit('estado', dados),
});

// O número não quebra no meio da linha.
// O número como a pessoa fala, no jeito da jornada de conectar: "(11) 90000-0001" no Brasil; fora dele, com o DDI. Sem
// quebrar no meio (espaço e hífen que não quebram).
const semQuebra = texto =>
  texto.replaceAll(' ', '\u00a0').replaceAll('-', '\u2011');
const comoSeFala = valor => {
  if (!valor) return '';
  const lido = parsePhoneNumberFromString(
    `+${String(valor).split('+').join('')}`
  );
  return lido?.country === 'BR' ? lido.formatNational() : phoneLabel(valor);
};
const numero = computed(() =>
  semQuebra(
    comoSeFala(state.value.cloud_phone || props.inbox.phone_number || '')
  )
);
const lido = computed(() => semQuebra(comoSeFala(state.value.phone)));

// O que a parte mostra, a partir da fase da conexão.
const venceuSemLer = computed(
  () => phase.value === 'stopped' && stoppedKey.value === 'EXPIRED'
);
const caiu = computed(() => phase.value === 'stopped' && !venceuSemLer.value);
const temCelular = computed(() =>
  ['connected', 'paused'].includes(phase.value)
);
const ligado = computed(
  () =>
    phase.value === 'connected' &&
    state.value.routing_enabled !== false &&
    Boolean(state.value.risk_accepted)
);
const faltaAceite = computed(
  () => temCelular.value && !state.value.risk_accepted
);
// Com todos os tipos escolhidos, "Todas as mensagens", em vez de "5 de 5 tipos".
const tiposMarcados = computed(
  () => enabledOriginsFor(state.value.disabled_origins || []).length
);
const resumoDosAjustes = computed(() => {
  const tipos = tiposMarcados.value;
  const ritmo = state.value.rate_limit_per_minute || 0;
  if (!tipos) return t('CANAL_24H.FRENTE.AJUSTAR_RESUMO_NADA', { ritmo });
  return tipos === ROUTING_ORIGINS.length
    ? t('CANAL_24H.FRENTE.AJUSTAR_RESUMO_TODAS', { ritmo })
    : t('CANAL_24H.FRENTE.AJUSTAR_RESUMO', {
        tipos,
        total: ROUTING_ORIGINS.length,
        ritmo,
      });
});
const enviadas = computed(() =>
  Object.values(state.value.stats?.by_origin || {}).reduce(
    (total, conta) => total + (conta?.sent || 0),
    0
  )
);
const semLigacoes = ref(false);
// #3748: quem chega pelo link antigo das ligações vê a parte já no bloco Atender ligações.
const veioDasLigacoes = ['ligacoes', 'calls-configuration'].includes(
  route.params.tab
);
const blocoLigacoes = ref(null);
watch(blocoLigacoes, bloco => {
  if (bloco && veioDasLigacoes) {
    bloco.$el?.scrollIntoView?.({ block: 'start', behavior: 'smooth' });
  }
});
const mostraLigacoes = computed(
  () => Boolean(props.inbox.whatsapp_hibrido) && temCelular.value
);

// Conectar (tela 33): o aceite vai logo depois do pedido; se não gravar, a tela 38 pede de novo quando o celular conectar.
const conectar = async () => {
  const ok = await connect();
  if (ok && !state.value.risk_accepted) {
    await save({ risk_accepted: true }, { semAviso: true });
  }
};

// QR Code (telas 34 e 35): renova sozinho quando a rodada vence com a tela aberta; no modo código, pede o código novo.
const modo = ref(
  typeof window !== 'undefined' &&
    window.matchMedia?.('(max-width: 639px)').matches
    ? 'codigo'
    : 'qr'
);
const renovacoes = ref(0);
const pareouNestaVisita = ref(false);
// Venceu com a aba do navegador escondida: não renova sozinho (ninguém está olhando); ao voltar, a tela oferece outro.
const venceuEscondido = ref(false);
const renovar = async () => {
  const ok = await reconnect();
  if (ok && modo.value === 'codigo') await requestCode();
};
const mostrarOutro = () => {
  renovacoes.value = 0;
  venceuEscondido.value = false;
  renovar();
};
const parou = computed(
  () =>
    venceuSemLer.value &&
    (!pareouNestaVisita.value ||
      venceuEscondido.value ||
      renovacoes.value >= RENOVACOES)
);
watch(phase, (atual, antes) => {
  // Quem só vê não lê o QR Code: a tela não pede código nem QR novo por ela.
  if (soPodeVer.value) return;
  if (atual === 'pairing') {
    pareouNestaVisita.value = true;
    if (modo.value === 'codigo' && !pairingCode.value && !isBusy.value) {
      requestCode();
    }
  }
  if (
    antes === 'pairing' &&
    venceuSemLer.value &&
    renovacoes.value < RENOVACOES
  ) {
    if (document.hidden) {
      venceuEscondido.value = true;
      return;
    }
    renovacoes.value += 1;
    renovar();
  }
});

// Celular de outro número (tela 37): tira ele uma vez por visita, sozinho, e mostra o QR Code para o certo.
const lidoErrado = ref('');
const tirouOErrado = ref(false);
const tirarOErrado = async () => {
  lidoErrado.value = lido.value;
  tirouOErrado.value = true;
  await renovar();
};
watch(
  phase,
  atual => {
    if (atual === 'wrong_number' && !tirouOErrado.value && !soPodeVer.value)
      tirarOErrado();
  },
  { immediate: true }
);

// Caiu e voltou (tela 40): o aviso verde só nesta visita.
const reconectandoDeCaiu = ref(false);
const voltou = ref(false);
const conectarDeNovo = () => {
  reconectandoDeCaiu.value = true;
  voltou.value = false;
  renovar();
};
watch(phase, atual => {
  if (atual === 'connected' && reconectandoDeCaiu.value) {
    voltou.value = true;
    reconectandoDeCaiu.value = false;
  }
});

// Preparando (tela 36) há muito tempo: a Ajuda aparece junto.
const preparandoDesde = ref(0);
watch(phase, atual => {
  if (atual === 'preparing' && !preparandoDesde.value) {
    preparandoDesde.value = Date.now();
  } else if (atual !== 'preparing') {
    preparandoDesde.value = 0;
  }
});
const ajudaNoPreparo = computed(
  () =>
    preparandoDesde.value > 0 && now.value - preparandoDesde.value >= HELP_AFTER
);

// A chave (tela 21). Desligar mantém o celular conectado (routing_enabled); ligar retoma a sessão pausada e liga o envio.
const mudando = ref(false);
const naoMudou = ref(false);
const mudarChave = async valor => {
  mudando.value = true;
  naoMudou.value = false;
  let ok = true;
  if (valor) {
    if (phase.value === 'paused') ok = await resume();
    if (ok && state.value.routing_enabled === false) {
      ok = await save({ routing_enabled: true }, { semAviso: true });
    }
  } else {
    ok = await save({ routing_enabled: false }, { semAviso: true });
  }
  naoMudou.value = !ok;
  mudando.value = false;
};

const aceiteNaoSalvou = ref(false);
const confirmarAceite = async () => {
  aceiteNaoSalvou.value = false;
  const ok = await save({ risk_accepted: true }, { semAviso: true });
  aceiteNaoSalvou.value = !ok;
};

const salvar = configuracoes => save(configuracoes, { semAviso: true });
const soPausar = () => mudarChave(false);
</script>

<template>
  <div data-parte-depois-24h class="flex flex-col gap-4">
    <p
      v-if="phase === 'loading'"
      role="status"
      class="flex items-center gap-2 m-0 text-sm text-n-slate-11"
    >
      <span
        class="i-lucide-loader-circle animate-spin motion-reduce:animate-none size-4"
        aria-hidden="true"
      />
      {{ t('CANAL_24H.CARREGANDO') }}
    </p>

    <CartaoDaParte
      v-else-if="phase === 'unavailable'"
      data-fora-do-ar
      :titulo="
        state.noAnswer
          ? t('CANAL_24H.FORA_DO_AR.TITULO')
          : t('CANAL_24H.FORA_DO_AR.NAO_ABRIU')
      "
    >
      <AvisoDaJornada
        tom="azul"
        girando
        :titulo="
          state.noAnswer
            ? t('CANAL_24H.FORA_DO_AR.TEXTO')
            : t('CANAL_24H.FORA_DO_AR.NAO_ABRIU_TEXTO')
        "
        :texto="
          [
            state.resuming === 'RESUME'
              ? t('CANAL_24H.FORA_DO_AR.RETOMANDO_RESUME')
              : state.resuming
                ? t('CANAL_24H.FORA_DO_AR.RETOMANDO_QR')
                : '',
            state.noAnswer ? t('CANAL_24H.FORA_DO_AR.ENQUANTO') : '',
          ]
            .filter(Boolean)
            .join(' ')
        "
      >
        <template #acoes>
          <BotaoDaJornada
            data-tentar-agora
            secundario
            icone="i-lucide-refresh-cw"
            :rotulo="t('CANAL_24H.FORA_DO_AR.TENTAR')"
            :carregando="retrying"
            @click="retry"
          />
        </template>
        <!-- #3868: o link diz quando usar ("Está demorando?"), sem uma frase acima que repita o nome dele. -->
        <template v-if="helpToo" #rodape>
          <PedirAjudaAEquipe
            discreto
            motivo="FORA_DO_AR"
            prefixo="CANAL_24H.AJUDA"
            :rotulo="t('CANAL_24H.FORA_DO_AR.DEMORANDO')"
            :caixa="inbox"
            oficial
          />
        </template>
      </AvisoDaJornada>
    </CartaoDaParte>

    <ConectarCelular
      v-else-if="phase === 'not_connected'"
      :inbox="inbox"
      :numero="numero"
      :ocupado="isBusy"
      @conectar="conectar"
    />

    <CartaoDaParte
      v-else-if="phase === 'preparing'"
      data-preparando
      :titulo="t('CANAL_24H.PREPARANDO.TITULO')"
    >
      <AvisoDaJornada
        tom="azul"
        girando
        :titulo="
          soPodeVer
            ? t('CANAL_24H.SO_VER.PREPARANDO')
            : t('CANAL_24H.PREPARANDO.TEXTO')
        "
        :texto="t('CANAL_24H.PREPARANDO.OFICIAL')"
      >
        <!-- #3868: desistir é link discreto com confirmação; a Ajuda, só depois de HELP_AFTER. -->
        <template v-if="ajudaNoPreparo || !soPodeVer" #rodape>
          <div class="flex flex-col items-start gap-1">
            <PedirAjudaAEquipe
              v-if="ajudaNoPreparo"
              motivo="PREPARANDO"
              prefixo="CANAL_24H.AJUDA"
              :rotulo="t('CANAL_24H.FORA_DO_AR.DEMORANDO')"
              :caixa="inbox"
              oficial
              discreto
            />
            <DesistirDoPreparo
              v-if="!soPodeVer"
              :ocupado="isBusy"
              @desistir="disconnect"
            />
          </div>
        </template>
      </AvisoDaJornada>
    </CartaoDaParte>

    <CartaoDaParte
      v-else-if="phase === 'wrong_number'"
      data-outro-numero
      :titulo="t('CANAL_24H.OUTRO_NUMERO.TITULO')"
    >
      <AvisoDaJornada
        tom="ambar"
        :girando="isBusy"
        icone="i-lucide-smartphone"
        :titulo="
          t('CANAL_24H.OUTRO_NUMERO.NADA_SAIU', { lido: lido || lidoErrado })
        "
        :texto="
          soPodeVer
            ? numero
              ? t('CANAL_24H.SO_VER.OUTRO_NUMERO', { numero })
              : ''
            : t(
                isBusy
                  ? 'CANAL_24H.OUTRO_NUMERO.TEXTO'
                  : 'CANAL_24H.OUTRO_NUMERO.PRONTO',
                { numero }
              )
        "
      >
        <!-- #3763: o pedido e o caminho juntos, no mesmo desenho dos outros estados de quem só vê. -->
        <PecaAQuemMuda
          v-if="soPodeVer"
          :chave="numero ? 'OUTRO_NUMERO_PECA' : 'OUTRO_NUMERO_SEM_NUMERO'"
          :caixa="inbox"
        />
        <template v-if="!isBusy && !soPodeVer" #acoes>
          <BotaoDaJornada
            data-celular-certo
            icone="i-lucide-qr-code"
            :rotulo="t('CANAL_24H.OUTRO_NUMERO.BOTAO')"
            @click="tirarOErrado"
          />
        </template>
      </AvisoDaJornada>
    </CartaoDaParte>

    <CartaoDaParte
      v-else-if="caiu"
      data-caiu
      :titulo="t('CANAL_24H.CAIU.CARTAO')"
    >
      <AvisoDaJornada
        tom="ambar"
        alerta
        :titulo="t('CANAL_24H.CAIU.TITULO')"
        :texto="t('CANAL_24H.CAIU.TEXTO')"
      >
        <PecaAQuemMuda
          v-if="soPodeVer"
          chave="CONECTAR_DE_NOVO"
          :caixa="inbox"
        />
        <p v-else class="m-0 text-sm text-n-slate-11">
          {{ t('CANAL_24H.CAIU.LEVA') }}
        </p>
        <template v-if="!soPodeVer" #acoes>
          <BotaoDaJornada
            data-conectar-de-novo
            icone="i-lucide-qr-code"
            :rotulo="t('CANAL_24H.CAIU.BOTAO')"
            :carregando="isBusy"
            @click="conectarDeNovo"
          />
        </template>
      </AvisoDaJornada>
      <details data-caiu-porque class="group">
        <summary
          class="flex items-center gap-1 text-sm font-semibold list-none cursor-pointer min-h-11 text-n-blue-11 hover:underline focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11 [&::-webkit-details-marker]:hidden"
        >
          {{ t('CANAL_24H.CAIU.PORQUE') }}
          <span
            class="i-lucide-chevron-down size-4 transition-transform group-open:rotate-180 motion-reduce:transition-none"
            aria-hidden="true"
          />
        </summary>
        <div class="flex flex-col gap-2 pt-1">
          <p class="m-0 text-sm text-n-slate-11">
            {{ t('CANAL_24H.CAIU.CAUSA') }}
          </p>
          <p class="m-0 text-sm text-n-slate-11">
            {{ t('CANAL_24H.CAIU.MENSAGENS') }}
          </p>
        </div>
      </details>
      <p
        v-if="inbox.whatsapp_hibrido"
        data-caiu-ligacoes
        class="m-0 text-sm text-n-slate-11"
      >
        {{ t('CANAL_24H.CAIU.LIGACOES') }}
      </p>
    </CartaoDaParte>

    <!-- Quem só vê não lê o QR Code: lendo (pairing), alguém está conectando e a tela muda sozinha; vencido sem ser lido,
    ninguém está, e a tela diz a quem pedir (não "está sendo conectado" para sempre). -->
    <CartaoDaParte
      v-else-if="phase === 'pairing' && soPodeVer"
      data-conectando-so-ver
      :titulo="t('CANAL_24H.SO_VER.QR_TITULO')"
    >
      <AvisoDaJornada
        tom="azul"
        icone="i-lucide-qr-code"
        :titulo="t('CANAL_24H.SO_VER.QR_TEXTO')"
        :texto="t('CANAL_24H.SO_VER.QR_DEPOIS')"
      />
    </CartaoDaParte>

    <CartaoDaParte
      v-else-if="venceuSemLer && soPodeVer"
      data-qr-venceu-so-ver
      :titulo="t('CANAL_24H.SO_VER.QR_VENCEU_TITULO')"
    >
      <PecaAQuemMuda chave="QR_VENCEU" :caixa="inbox" />
    </CartaoDaParte>

    <QrDoCelular
      v-else-if="phase === 'pairing' || venceuSemLer"
      v-model:modo="modo"
      :inbox="inbox"
      :numero="numero"
      :qr-data-url="qrDataUrl"
      :time-left="timeLeft"
      :pairing-code="pairingCode"
      :ocupado="isBusy"
      :parou="parou"
      :outro-lido="tirouOErrado ? lidoErrado : ''"
      @pedir-codigo="requestCode"
      @mostrar-outro="mostrarOutro"
    />

    <template v-else-if="temCelular">
      <AvisoDaJornada
        v-if="voltou"
        data-voltou
        tom="verde"
        :titulo="t('CANAL_24H.VOLTOU')"
      />
      <!-- Falta o aceite (tela 38): só ele e o desconectar, para nada verde dizer que já está respondendo. -->
      <FaltaAceite
        v-if="faltaAceite"
        :caixa="inbox"
        :ocupado="isBusy"
        :nao-salvou="aceiteNaoSalvou"
        @confirmar="confirmarAceite"
      />
      <template v-else>
        <AvisosDoCelular
          :estado="state"
          :agora="now"
          :conta-id="route.params.accountId"
          :caixa="inbox"
        />
        <CelularLigado
          :ligado="ligado"
          :pausado="phase === 'paused'"
          :com-ligacoes="mostraLigacoes && !semLigacoes"
          :nada-marcado="!tiposMarcados"
          :numero="numero"
          :enviadas="enviadas"
          :mudando="mudando"
          :nao-mudou="naoMudou"
          @update:ligado="mudarChave"
        >
          <template #estado>
            <AvisosDoCelular
              onde="frente"
              :estado="state"
              :agora="now"
              :conta-id="route.params.accountId"
            />
          </template>
          <BotaoAjustar
            v-model:aberto="ajustesAbertos"
            controla="d24-ajustes"
            :titulo="t('CANAL_24H.FRENTE.AJUSTAR')"
            :titulo-so-ver="t('CANAL_24H.FRENTE.COMO_ESTA')"
            :resumo="resumoDosAjustes"
          />
          <!-- Quem só vê lê o resumo acima, sem as escolhas, e abre os últimos 7 dias daqui mesmo. -->
          <div
            v-show="ajustesAbertos || soPodeVer"
            id="d24-ajustes"
            data-d24-ajustes
            class="flex flex-col divide-y divide-n-weak"
          >
            <template v-if="!soPodeVer">
              <OQuePodeSair
                :disabled-origins="state.disabled_origins || []"
                :salvar="salvar"
              />
              <RitmoDoCelular
                :ritmo="state.rate_limit_per_minute"
                :ritmo-campanha="state.campaign_rate_limit_per_minute || 0"
                :salvar="salvar"
              />
            </template>
            <UltimosSeteDias
              v-if="seteDiasAbertos"
              :por-origem="state.stats?.by_origin || {}"
            />
            <div
              class="flex flex-col gap-2"
              :class="soPodeVer && !seteDiasAbertos ? '' : 'pt-4'"
            >
              <button
                v-if="!seteDiasAbertos"
                type="button"
                data-ver-sete-dias
                class="self-start px-0 text-sm font-semibold min-h-11 text-n-blue-11 hover:underline focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
                @click="seteDiasAbertos = true"
              >
                {{ t('CANAL_24H.FRENTE.VER_SETE_DIAS') }}
              </button>
              <p class="m-0 text-sm text-n-slate-11">
                {{ t('CANAL_24H.LIGADO.DICA_14') }}
              </p>
            </div>
          </div>
        </CelularLigado>
        <LigacoesDaCaixa
          v-if="mostraLigacoes && !semLigacoes"
          :key="`ligacoes-${inbox.id}-${phase}`"
          ref="blocoLigacoes"
          data-hybrid-ligacoes
          :inbox="inbox"
          tela-nova
          @sem-ligacoes="semLigacoes = true"
          @religar-celular="mudarChave(true)"
        />
      </template>
      <!-- Quem só pode ver não desconecta: o cartão some, em vez de um botão travado. -->
      <DesconectarCelular
        v-if="!soPodeVer"
        :ocupado="isBusy && !mudando"
        :pode-pausar="ligado && !faltaAceite"
        :com-ligacoes="mostraLigacoes && !semLigacoes && !faltaAceite"
        @desconectar="disconnect"
        @pausar="soPausar"
      />
    </template>
  </div>
</template>
