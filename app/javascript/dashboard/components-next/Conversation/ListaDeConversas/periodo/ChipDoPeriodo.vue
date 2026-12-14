<script setup>
// #3901 — o chip do filtro "Última mensagem" ("Última mensagem: últimos 7 dias ✕"), na
// linha das pílulas, ao lado do chip do status. O ✕ (44 px) tira o filtro.
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { rotuloDoPeriodo } from './rotuloDoPeriodo';

const props = defineProps({
  periodo: { type: [String, Object], required: true },
});
const emit = defineEmits(['limpar']);
const { t } = useI18n();

const texto = computed(() =>
  t('LISTA_DE_CONVERSAS.PERIODO.NO_CHIP', {
    periodo: rotuloDoPeriodo(props.periodo, t),
  })
);
</script>

<template>
  <span
    data-chip-do-periodo
    class="inline-flex items-center flex-shrink-0 h-8 gap-1.5 ps-3 text-sm font-medium rounded-full bg-n-blue-3 text-n-blue-12"
  >
    <span class="i-lucide-calendar size-4 text-n-blue-11" aria-hidden="true" />
    {{ texto }}
    <button
      type="button"
      data-tirar-periodo
      :aria-label="t('LISTA_DE_CONVERSAS.PERIODO.TIRAR')"
      class="relative flex items-center justify-center size-8 p-0 bg-transparent border-0 rounded-full text-n-blue-12 hover:bg-n-blue-4 after:absolute after:-inset-1.5 after:content-['']"
      @click="emit('limpar')"
    >
      <span class="i-lucide-x size-4" aria-hidden="true" />
    </button>
  </span>
</template>
