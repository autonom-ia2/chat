<script setup>
// #3669 (telas 33 e 34) — "Esse número não está no WhatsApp Business de nenhum celular?": a resposta curta e quem resolve.
import { ref } from 'vue';
import PedirAjudaAEquipe from '../../../canais/conectar/PedirAjudaAEquipe.vue';

defineProps({
  inbox: { type: Object, required: true },
});

const aberto = ref(false);
</script>

<template>
  <div data-sem-business class="flex flex-col gap-3">
    <button
      type="button"
      class="self-start p-0 text-sm font-semibold text-start underline-offset-2 hover:underline min-h-11 text-n-blue-11 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-blue-11"
      :aria-expanded="aberto"
      @click="aberto = !aberto"
    >
      {{ $t('CANAL_24H.CONECTAR.SEM_BUSINESS') }}
    </button>
    <div
      v-if="aberto"
      class="flex flex-col gap-3 p-4 rounded-xl bg-n-alpha-1 ring-1 ring-inset ring-n-weak"
    >
      <p class="m-0 text-sm leading-relaxed text-n-slate-12">
        {{ $t('CANAL_24H.CONECTAR.SEM_BUSINESS_TEXTO') }}
      </p>
      <PedirAjudaAEquipe
        motivo="SEM_BUSINESS"
        prefixo="CANAL_24H.AJUDA"
        :caixa="inbox"
        oficial
        discreto
      />
    </div>
  </div>
</template>
