<script setup>
// #3669 (telas 34 e 35) — ler o QR Code com o celular deste número, ou digitar um código nele. O QR se renova sozinho
// (DepoisDe24Horas pede outro quando a rodada vence, até 3 vezes); depois disso, `parou` mostra "Mostrar outro". No modo
// código, um código novo depois da renovação vem com o aviso de que mudou.
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import AvisoDaJornada from '../../../canais/conectar/AvisoDaJornada.vue';
import BotaoDaJornada from '../../../canais/conectar/BotaoDaJornada.vue';
import CartaoDaParte from '../CartaoDaParte.vue';
import SemWhatsappBusiness from './SemWhatsappBusiness.vue';

const props = defineProps({
  inbox: { type: Object, required: true },
  numero: { type: String, default: '' },
  qrDataUrl: { type: String, default: '' },
  // "m:ss", do useCelularDe24h.
  timeLeft: { type: String, default: '' },
  pairingCode: { type: String, default: '' },
  ocupado: { type: Boolean, default: false },
  parou: { type: Boolean, default: false },
  // O número do celular errado que acabou de sair (tela 37 → 34).
  outroLido: { type: String, default: '' },
});
const emit = defineEmits(['pedirCodigo', 'mostrarOutro']);
const modo = defineModel('modo', { type: String, default: 'qr' });
const { t } = useI18n();

const tempo = computed(() => {
  const [minutos, segundos] = props.timeLeft.split(':').map(Number);
  if (!Number.isFinite(minutos) || !Number.isFinite(segundos)) return '';
  return minutos ? `${minutos} min ${segundos} s` : `${segundos} s`;
});

// No modo código (o padrão no celular), o título fala de código, não de QR Code.
const titulo = computed(() => {
  if (modo.value === 'codigo') {
    return props.numero
      ? t('CANAL_24H.QR.TITULO_CODIGO', { numero: props.numero })
      : t('CANAL_24H.QR.TITULO_CODIGO_SEM_NUMERO');
  }
  return props.numero
    ? t('CANAL_24H.QR.TITULO', { numero: props.numero })
    : t('CANAL_24H.QR.TITULO_SEM_NUMERO');
});
const passos = computed(() => [
  props.numero
    ? t('CANAL_24H.QR.PASSO_1', { numero: props.numero })
    : t('CANAL_24H.QR.PASSO_1_SEM_NUMERO'),
  t('CANAL_24H.QR.PASSO_2'),
  modo.value === 'codigo'
    ? t('CANAL_24H.QR.PASSO_3_CODIGO')
    : t('CANAL_24H.QR.PASSO_3'),
]);

// Código novo depois de já ter mostrado outro: avisa que mudou (tela 35).
const codigoMudou = ref(false);
let ultimoCodigo = '';
watch(
  () => props.pairingCode,
  codigo => {
    if (!codigo) return;
    codigoMudou.value = Boolean(ultimoCodigo) && codigo !== ultimoCodigo;
    ultimoCodigo = codigo;
  }
);

const usarCodigo = () => {
  modo.value = 'codigo';
  if (!props.pairingCode) emit('pedirCodigo');
};
</script>

<template>
  <CartaoDaParte data-qr :titulo="titulo" :apoio="$t('CANAL_24H.QR.APOIO')">
    <AvisoDaJornada
      v-if="outroLido && numero"
      data-outro-saiu
      tom="ambar"
      icone="i-lucide-smartphone"
      :titulo="$t('CANAL_24H.QR.OUTRO_NUMERO', { lido: outroLido, numero })"
    />

    <AvisoDaJornada
      v-if="parou"
      data-qr-parou
      tom="ambar"
      icone="i-lucide-timer-off"
      :titulo="$t('CANAL_24H.QR.PAROU_TITULO')"
      :texto="$t('CANAL_24H.QR.PAROU_TEXTO')"
    >
      <template #acoes>
        <BotaoDaJornada
          data-mostrar-outro
          icone="i-lucide-refresh-cw"
          :rotulo="$t('CANAL_24H.QR.MOSTRAR_OUTRO')"
          :carregando="ocupado"
          @click="emit('mostrarOutro')"
        />
      </template>
    </AvisoDaJornada>

    <div v-else class="flex flex-col gap-6 md:flex-row md:items-center">
      <div
        class="flex flex-col items-center gap-2 text-center md:w-56 shrink-0"
      >
        <template v-if="modo === 'qr'">
          <div
            class="grid p-3 bg-white rounded-2xl ring-1 ring-inset ring-n-weak size-56 place-items-center"
          >
            <img
              v-if="qrDataUrl"
              data-qr-imagem
              :src="qrDataUrl"
              :alt="$t('CANAL_24H.QR.IMAGEM')"
              class="size-full"
            />
            <span
              v-else
              class="flex flex-col items-center gap-2 text-sm text-[#475569]"
              role="status"
            >
              <span
                class="i-lucide-loader-circle animate-spin motion-reduce:animate-none size-6"
                aria-hidden="true"
              />
              {{ $t('CANAL_24H.QR.PREPARANDO') }}
            </span>
          </div>
          <p v-if="qrDataUrl && tempo" class="m-0 text-sm text-n-slate-11">
            <strong class="font-semibold text-n-slate-12">
              {{ $t('CANAL_24H.QR.VALE', { tempo }) }}
            </strong>
            <br />
            {{ $t('CANAL_24H.QR.RENOVA') }}
          </p>
        </template>
        <template v-else>
          <p class="m-0 text-sm font-semibold text-n-slate-12">
            {{ $t('CANAL_24H.QR.CODIGO_TITULO') }}
          </p>
          <p
            v-if="pairingCode"
            data-codigo
            class="px-4 py-3 m-0 font-mono text-2xl font-semibold tracking-widest rounded-xl bg-n-alpha-1 ring-1 ring-inset ring-n-weak text-n-slate-12"
          >
            {{ pairingCode }}
          </p>
          <p
            v-else-if="ocupado"
            role="status"
            class="flex items-center gap-2 m-0 text-sm text-n-slate-11"
          >
            <span
              class="i-lucide-loader-circle animate-spin motion-reduce:animate-none size-4"
              aria-hidden="true"
            />
            {{ $t('CANAL_24H.QR.CODIGO_PEDINDO') }}
          </p>
          <template v-else>
            <p class="m-0 text-sm text-n-slate-11">
              {{ $t('CANAL_24H.QR.CODIGO_NAO_VEIO') }}
            </p>
            <BotaoDaJornada
              data-codigo-de-novo
              secundario
              :rotulo="$t('CANAL_24H.QR.CODIGO_DE_NOVO')"
              @click="emit('pedirCodigo')"
            />
          </template>
          <p
            v-if="codigoMudou && pairingCode"
            data-codigo-mudou
            role="status"
            class="m-0 text-sm font-semibold text-n-amber-11"
          >
            {{ $t('CANAL_24H.QR.CODIGO_MUDOU') }}
          </p>
        </template>
      </div>

      <ol class="flex flex-col flex-1 gap-4 p-0 m-0 list-none">
        <li
          v-for="(passo, indice) in passos"
          :key="indice"
          class="flex items-start gap-3 text-base leading-relaxed text-n-slate-12"
        >
          <span
            class="grid text-sm font-semibold rounded-full shrink-0 size-7 place-items-center bg-n-blue-3 text-n-blue-11"
            aria-hidden="true"
          >
            {{ indice + 1 }}
          </span>
          <span>{{ passo }}</span>
        </li>
      </ol>
    </div>

    <!-- Os dois caminhos de ajuda, um embaixo do outro, com o mesmo jeito de link. -->
    <div class="flex flex-col gap-2">
      <button
        v-if="!parou && modo === 'qr'"
        data-usar-codigo
        type="button"
        class="self-start p-0 text-sm font-semibold text-start underline-offset-2 hover:underline min-h-11 text-n-blue-11 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-blue-11"
        @click="usarCodigo"
      >
        {{ $t('CANAL_24H.QR.VER_CODIGO') }}
      </button>
      <button
        v-else-if="!parou"
        data-usar-qr
        type="button"
        class="self-start p-0 text-sm font-semibold text-start underline-offset-2 hover:underline min-h-11 text-n-blue-11 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-blue-11"
        @click="modo = 'qr'"
      >
        {{ $t('CANAL_24H.QR.VER_QR') }}
      </button>
      <SemWhatsappBusiness :inbox="inbox" />
    </div>
  </CartaoDaParte>
</template>
