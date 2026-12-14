<script setup>
// #3669 — a escolha salva na hora: "Salvando…", depois "✓ Salvo · Desfazer". Desfazer volta como estava e diz isso.
// A linha some sozinha depois de alguns segundos; quem lê a tela com leitor ouve a mudança (role="status").
import { onBeforeUnmount, ref, watch } from 'vue';

const props = defineProps({
  // '' (nada a dizer), 'salvando', 'salvo' ou 'desfeito'.
  estado: { type: String, default: '' },
  desfazendo: { type: Boolean, default: false },
  // O que ficou salvo, em palavras ("Salvo. Agora Clara responde aqui."); vazio, só "Salvo".
  texto: { type: String, default: '' },
});
defineEmits(['desfazer']);

const SOME_EM_MS = 8000;
const visivel = ref(false);
let relogio = null;

watch(
  () => props.estado,
  estado => {
    clearTimeout(relogio);
    visivel.value = Boolean(estado);
    if (estado === 'salvo' || estado === 'desfeito') {
      relogio = setTimeout(() => {
        visivel.value = false;
      }, SOME_EM_MS);
    }
  },
  { immediate: true }
);
onBeforeUnmount(() => clearTimeout(relogio));
</script>

<template>
  <p
    role="status"
    data-salvo-desfazer
    :data-estado="visivel ? estado : ''"
    class="m-0 text-sm"
    :class="
      visivel ? 'flex flex-wrap items-center gap-x-3 min-h-11' : 'sr-only'
    "
  >
    <template v-if="visivel && estado === 'salvando'">
      <span class="inline-flex items-center gap-1.5 text-n-slate-11">
        <span
          class="i-lucide-loader-circle size-4 animate-spin motion-reduce:animate-none"
          aria-hidden="true"
        />
        {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.QUEM_ATENDE.SALVANDO') }}
      </span>
    </template>
    <template v-else-if="visivel && estado === 'salvo'">
      <span class="inline-flex items-center gap-1.5 font-medium text-n-teal-11">
        <span class="i-lucide-check size-4" aria-hidden="true" />
        {{ texto || $t('CANAIS_DE_ATENDIMENTO.CANAL.QUEM_ATENDE.SALVO') }}
      </span>
      <button
        type="button"
        data-desfazer
        :disabled="desfazendo"
        class="inline-flex items-center px-1 font-semibold underline rounded-lg min-h-11 text-n-blue-11 underline-offset-4 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11 disabled:opacity-70"
        @click="$emit('desfazer')"
      >
        {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.QUEM_ATENDE.DESFAZER') }}
      </button>
    </template>
    <template v-else-if="visivel && estado === 'desfeito'">
      <span
        class="inline-flex items-center gap-1.5 font-medium text-n-slate-11"
      >
        <span class="i-lucide-undo-2 size-4" aria-hidden="true" />
        {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.QUEM_ATENDE.DESFEITO') }}
      </span>
    </template>
  </p>
</template>
