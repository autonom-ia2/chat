<script setup>
import { computed } from 'vue';
import { MICROFONE, SITUACOES, useVozDoGuia } from './useVozDoGuia';

// O toque que começa a conversa por voz (#4086), em cima do campo de escrever. Com a voz ligada ele sai: a barra já está
// na tela. Numa ligação também: o Guia ouviria o cliente, e ela pode escrever.
// `discreto`: há outro botão mais importante na tela.
defineProps({ discreto: { type: Boolean, default: false } });
const { estado, conversar } = useVozDoGuia();
const parada = computed(
  () =>
    [SITUACOES.DESLIGADA, SITUACOES.FIM].includes(estado.situacao) &&
    !estado.emLigacao
);
// Recusado uma vez, o botão pede de novo; nos passos, ela já sabe o que fazer e volta a ser "Conversar".
const pedirDeNovo = computed(() => estado.microfone === MICROFONE.DESLIGADO);
// A voz acabou de não abrir: dá para tentar outra vez, mas o caminho agora é escrever.
const naoAbriu = computed(() => estado.microfone === MICROFONE.SEM_VOZ);
</script>

<template>
  <button
    v-if="parada"
    type="button"
    data-conversar
    class="flex items-center justify-center w-full gap-2 mb-3 text-[1.0625rem] font-medium h-[3.25rem] rounded-2xl focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-blue-9"
    :class="
      pedirDeNovo || naoAbriu || discreto
        ? 'ring-1 ring-inset ring-n-strong bg-n-solid-1 text-n-slate-12'
        : 'bg-n-blue-11 text-white hover:bg-n-blue-12 dark:bg-n-blue-9 dark:text-n-slate-1 dark:hover:bg-n-blue-11'
    "
    @click="conversar"
  >
    <span
      :class="pedirDeNovo ? 'i-lucide-mic' : 'i-lucide-audio-lines'"
      class="size-5"
      aria-hidden="true"
    />
    {{
      pedirDeNovo ? $t('GUIA_VOZ.LIGAR_MICROFONE') : $t('GUIA_VOZ.CONVERSAR')
    }}
  </button>
  <template v-else />
</template>
