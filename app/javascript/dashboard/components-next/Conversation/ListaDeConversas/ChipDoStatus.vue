<script setup>
// #2202 — o chip do status ("Resolvidas ✕", "Adiadas ✕", "Pendentes ✕", "Todos os status ✕") no
// começo da linha das pílulas, sempre que a lista não está nas abertas. O ✕ volta para as abertas.
// Desenho igual ao do ChipDoPeriodo (#3901), para os dois filtros lado a lado parecerem a mesma coisa.
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';

const props = defineProps({
  status: { type: String, required: true },
});
const emit = defineEmits(['limpar']);
const { t } = useI18n();

const NOMES = {
  resolved: 'RESOLVIDAS',
  snoozed: 'ADIADAS',
  pending: 'PENDENTES',
  all: 'TODOS_OS_STATUS',
};
// Status que a lista nova não nomeia: o nome que o filtro de sempre dá a ele.
const nome = computed(() =>
  NOMES[props.status]
    ? t(`LISTA_DE_CONVERSAS.CABECALHO.${NOMES[props.status]}`)
    : t(`CHAT_LIST.CHAT_STATUS_FILTER_ITEMS.${props.status}.TEXT`)
);
</script>

<template>
  <!-- #3901: no mesmo desenho do chip "Última mensagem": nome em azul-claro e só o ✕ (44 px) é botão. -->
  <span
    data-chip-do-status
    class="inline-flex items-center flex-shrink-0 h-8 gap-1.5 ps-3 text-sm font-medium rounded-full bg-n-blue-3 text-n-blue-12"
  >
    {{ nome }}
    <button
      type="button"
      :aria-label="`${nome}. ${t('LISTA_DE_CONVERSAS.CABECALHO.VOLTAR_ABERTAS')}`"
      class="relative flex items-center justify-center size-8 p-0 bg-transparent border-0 rounded-full text-n-blue-12 hover:bg-n-blue-4 after:absolute after:-inset-1.5 after:content-['']"
      @click="emit('limpar')"
    >
      <span class="i-lucide-x size-4" aria-hidden="true" />
    </button>
  </span>
</template>
