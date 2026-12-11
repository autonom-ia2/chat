<script setup>
// #3669 — o código do chat do site, aberto pelo cartão do topo: a pessoa copia e manda para quem cuida do site, sem
// procurar a aba "Script" no fim de Mais ajustes.
import { ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';

const props = defineProps({
  codigo: { type: String, default: '' },
});

const { t } = useI18n();
const dialogo = ref(null);

const copiar = async () => {
  try {
    await copyTextToClipboard(props.codigo);
  } catch {
    // O navegador recusou a cópia: o diálogo fica aberto, e o código já se seleciona com um toque.
    useAlert(t('CANAIS_DE_ATENDIMENTO.CANAL.CODIGO.NAO_COPIOU'), {
      duration: 10000,
    });
    return;
  }
  useAlert(t('CANAIS_DE_ATENDIMENTO.CANAL.CODIGO.COPIADO'));
  dialogo.value?.close();
};

defineExpose({ open: () => dialogo.value?.open() });
</script>

<template>
  <Dialog
    ref="dialogo"
    type="edit"
    width="2xl"
    mobile-margin
    :title="$t('CANAIS_DE_ATENDIMENTO.CANAL.CODIGO.TITULO')"
    :description="$t('CANAIS_DE_ATENDIMENTO.CANAL.CODIGO.TEXTO')"
    :confirm-button-label="$t('CANAIS_DE_ATENDIMENTO.CANAL.CODIGO.COPIAR')"
    :cancel-button-label="$t('CANAIS_DE_ATENDIMENTO.CANAL.CODIGO.FECHAR')"
    @confirm="copiar"
  >
    <!-- Um "Copiar" só, o do rodapé; o código quebra a linha e cabe no celular. -->
    <pre
      class="p-4 m-0 overflow-auto text-sm rounded-xl max-h-60 bg-n-alpha-1 text-n-slate-12 whitespace-pre-wrap break-all select-all"
      data-codigo
    ><code>{{ codigo }}</code></pre>
  </Dialog>
</template>
