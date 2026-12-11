<script setup>
// #3669 (tela 33) — o celular ainda não está conectado. O aceite do risco vem antes do QR Code: sem ele marcado, o botão
// não conecta e diz o que falta. O aceite segue com o pedido de conectar (DepoisDe24Horas o grava logo depois).
import { ref, nextTick } from 'vue';
import CheckCard from 'dashboard/components-next/check-card/CheckCard.vue';
import BotaoDaJornada from '../../../canais/conectar/BotaoDaJornada.vue';
import CartaoDaParte from '../CartaoDaParte.vue';
import ComoSaiAResposta from './ComoSaiAResposta.vue';
import SemWhatsappBusiness from './SemWhatsappBusiness.vue';

defineProps({
  inbox: { type: Object, required: true },
  numero: { type: String, default: '' },
  ocupado: { type: Boolean, default: false },
});
const emit = defineEmits(['conectar']);

const aceito = ref(false);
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
    :titulo="$t('CANAL_24H.CONECTAR.TITULO')"
    :apoio="$t('CANAL_24H.CONECTAR.TEXTO')"
  >
    <ComoSaiAResposta />
    <div
      class="flex flex-col gap-4 p-4 rounded-xl ring-1 ring-inset ring-n-weak sm:p-5"
    >
      <h4 class="m-0 text-base font-semibold text-n-slate-12">
        {{ $t('CANAL_24H.CONECTAR.ANTES') }}
      </h4>
      <div ref="aceite">
        <CheckCard
          data-aceite
          :model-value="aceito"
          :title="$t('CANAL_24H.ACEITE_TITULO')"
          :description="$t('CANAL_24H.ACEITE')"
          @update:model-value="aoMarcar"
        />
      </div>
      <p
        v-if="faltaAceite"
        data-falta-aceite
        role="alert"
        class="flex items-center gap-2 m-0 text-sm font-semibold text-n-amber-11"
      >
        <span class="i-lucide-arrow-up size-4 shrink-0" aria-hidden="true" />
        {{ $t('CANAL_24H.CONECTAR.FALTA_ACEITE') }}
      </p>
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
      <SemWhatsappBusiness :inbox="inbox" />
    </div>
  </CartaoDaParte>
</template>
