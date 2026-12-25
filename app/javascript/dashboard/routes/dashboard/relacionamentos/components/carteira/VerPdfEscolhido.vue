<script setup>
import { onScopeDispose, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';

// #4222 — "Ver PDF" do arquivo que a pessoa escolheu e ainda não foi guardado:
// o do computador (`arquivo`, o File) ou o da conversa (`url`). Sem nenhum dos
// dois (a página foi recarregada), não aparece.
const props = defineProps({
  arquivo: { type: Object, default: null },
  url: { type: String, default: '' },
});

const { t } = useI18n();
const doArquivo = ref('');
const soltar = () => {
  if (doArquivo.value) URL.revokeObjectURL(doArquivo.value);
  doArquivo.value = '';
};

watch(
  () => props.arquivo,
  arquivo => {
    soltar();
    if (arquivo instanceof Blob) doArquivo.value = URL.createObjectURL(arquivo);
  },
  { immediate: true }
);
onScopeDispose(soltar);
</script>

<!-- eslint-disable-next-line vue/no-root-v-if -->
<template>
  <a
    v-if="doArquivo || url"
    :href="doArquivo || url"
    target="_blank"
    rel="noopener noreferrer"
    data-carteira="ver-pdf-escolhido"
    class="inline-flex items-center self-start gap-2 text-base font-medium underline rounded-lg min-h-11 underline-offset-2 text-n-blue-11 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand"
  >
    <span aria-hidden="true" class="i-lucide-file-text size-4 shrink-0" />
    {{ t('RELACIONAMENTOS_CARTEIRA.GAVETA.RODAPE.VER_PDF') }}
  </a>
</template>
