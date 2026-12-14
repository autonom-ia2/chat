<script setup>
// #3868 — no Preparando, desistir é a saída rara: um link discreto, com confirmação (como na tela antiga). Como botão
// grande e único, parecia "ok" e acabava com a espera num toque.
import { ref } from 'vue';
import { useI18n } from 'vue-i18n';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';

defineProps({
  ocupado: { type: Boolean, default: false },
});
const emit = defineEmits(['desistir']);

const { t } = useI18n();
const dialogo = ref(null);

const confirmar = () => {
  emit('desistir');
  dialogo.value?.close();
};
</script>

<template>
  <div>
    <button
      data-desistir
      type="button"
      :disabled="ocupado"
      class="inline-flex items-center px-1 py-2.5 text-sm font-semibold underline rounded-lg min-h-11 underline-offset-4 text-n-slate-11 hover:text-n-ruby-11 disabled:opacity-60 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand"
      @click="dialogo?.open()"
    >
      {{ t('CANAL_24H.PREPARANDO.DESISTIR') }}
    </button>
    <Dialog
      ref="dialogo"
      type="alert"
      :title="t('CANAL_24H.PREPARANDO.DESISTIR_PERGUNTA')"
      :description="t('CANAL_24H.PREPARANDO.DESISTIR_TEXTO')"
      :confirm-button-label="t('CANAL_24H.PREPARANDO.DESISTIR_CONFIRMAR')"
      :cancel-button-label="t('CANAL_24H.PREPARANDO.DESISTIR_CANCELAR')"
      @confirm="confirmar"
    />
  </div>
</template>
