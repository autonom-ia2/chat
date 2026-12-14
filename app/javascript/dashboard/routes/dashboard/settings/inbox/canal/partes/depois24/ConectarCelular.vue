<script setup>
// #3669 (tela 33) — o celular ainda não está conectado. O aceite do risco vem antes do QR Code: sem ele marcado, o botão
// não conecta e diz o que falta. O aceite segue com o pedido de conectar (DepoisDe24Horas o grava logo depois).
import { ref, nextTick } from 'vue';
import CheckCard from 'dashboard/components-next/check-card/CheckCard.vue';
import BotaoDaJornada from '../../../canais/conectar/BotaoDaJornada.vue';
import CartaoDaParte from '../CartaoDaParte.vue';
import ComoSaiAResposta from './ComoSaiAResposta.vue';
import SemWhatsappBusiness from './SemWhatsappBusiness.vue';
import PecaAQuemMuda from './PecaAQuemMuda.vue';
import { useSoPodeVerOCanal } from './soPodeVerOCanal';

defineProps({
  inbox: { type: Object, required: true },
  numero: { type: String, default: '' },
  ocupado: { type: Boolean, default: false },
});
const emit = defineEmits(['conectar']);
// Quem só vê (#3791) não marca o aceite nem conecta: lê a quem pedir. "Ver como a resposta sai" segue para ela.
const soPodeVer = useSoPodeVerOCanal();

const aceito = ref(false);
const comoSaiAberto = ref(false);
const faltaAceite = ref(false);
const aceite = ref(null);

const conectar = async () => {
  if (!aceito.value) {
    faltaAceite.value = true;
    await nextTick();
    aceite.value?.querySelector('input')?.focus();
    return;
  }
  faltaAceite.value = false;
  emit('conectar');
};

const aoMarcar = valor => {
  aceito.value = valor;
  if (valor) faltaAceite.value = false;
};
</script>

<template>
  <CartaoDaParte
    data-conectar
    :titulo="
      soPodeVer
        ? $t('CANAL_24H.SO_VER.CONECTAR_TITULO')
        : $t('CANAL_24H.CONECTAR.TITULO')
    "
    :apoio="
      soPodeVer
        ? $t('CANAL_24H.SO_VER.CONECTAR_TEXTO')
        : $t('CANAL_24H.CONECTAR.TEXTO')
    "
  >
    <PecaAQuemMuda v-if="soPodeVer" chave="CONECTAR" :caixa="inbox" />
    <div v-else ref="aceite">
      <CheckCard
        data-aceite
        :model-value="aceito"
        :title="$t('CANAL_24H.ACEITE_TITULO')"
        :description="$t('CANAL_24H.ACEITE')"
        @update:model-value="aoMarcar"
      />
    </div>
    <p
      v-if="faltaAceite && !soPodeVer"
      data-falta-aceite
      role="alert"
      class="flex items-center gap-2 m-0 text-sm font-semibold text-n-amber-11"
    >
      <span class="i-lucide-arrow-up size-4 shrink-0" aria-hidden="true" />
      {{ $t('CANAL_24H.CONECTAR.FALTA_ACEITE') }}
    </p>
    <div v-if="!soPodeVer" class="flex flex-col gap-2">
      <BotaoDaJornada
        data-botao-conectar
        class="self-start"
        icone="i-lucide-qr-code"
        :rotulo="$t('CANAL_24H.CONECTAR.BOTAO')"
        :carregando="ocupado"
        @click="conectar"
      />
      <p class="m-0 text-sm text-n-slate-11">
        {{
          numero
            ? $t('CANAL_24H.CONECTAR.PRECISA', { numero })
            : $t('CANAL_24H.CONECTAR.PRECISA_SEM_NUMERO')
        }}
      </p>
    </div>
    <div class="flex flex-col gap-3 pt-3 border-t border-n-weak">
      <button
        type="button"
        data-ver-como-sai
        class="flex items-center self-start gap-1 px-0 text-sm font-semibold min-h-11 text-n-blue-11 hover:underline focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
        :aria-expanded="comoSaiAberto"
        aria-controls="d24-como-sai"
        @click="comoSaiAberto = !comoSaiAberto"
      >
        {{ $t('CANAL_24H.CONECTAR.VER_COMO_SAI') }}
        <span
          class="i-lucide-chevron-down size-4 transition-transform motion-reduce:transition-none"
          :class="comoSaiAberto ? 'rotate-180' : ''"
          aria-hidden="true"
        />
      </button>
      <div v-show="comoSaiAberto" id="d24-como-sai">
        <ComoSaiAResposta />
      </div>
      <SemWhatsappBusiness v-if="!soPodeVer" :inbox="inbox" />
    </div>
  </CartaoDaParte>
</template>
