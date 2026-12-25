<script setup>
import { useRouter } from 'vue-router';
import { useMapGetter } from 'dashboard/composables/store';
import Button from 'dashboard/components-next/button/Button.vue';

// #4085 — o que dá para fazer com a campanha que ficou marcada: cancelar num toque e, se ela parou, ver onde.
defineProps({
  campanha: { type: Object, required: true },
  cancelando: { type: Boolean, default: false },
  ocupado: { type: Boolean, default: false },
  // O id da frase que diz qual é a campanha, para o leitor de tela.
  descrita: { type: String, default: undefined },
});
defineEmits(['cancelar']);

const router = useRouter();
const accountId = useMapGetter('getCurrentAccountId');
</script>

<template>
  <div
    v-if="campanha.cancela || campanha.tela"
    class="flex flex-wrap gap-3 mt-2"
  >
    <Button
      v-if="campanha.cancela"
      data-cancelar-campanha
      :label="
        cancelando
          ? $t('AUTONOMIA_GUIDE.DONE.CANCELING_CAMPAIGN')
          : $t('AUTONOMIA_GUIDE.DONE.CANCEL_CAMPAIGN')
      "
      :is-loading="cancelando"
      :aria-disabled="ocupado"
      :aria-describedby="descrita"
      icon="i-lucide-undo-2"
      class="min-h-11"
      slate
      faded
      @click="$emit('cancelar')"
    />
    <Button
      v-if="campanha.tela"
      data-ver-campanha
      :label="$t('AUTONOMIA_GUIDE.DONE.SEE_CAMPAIGN')"
      class="min-h-11"
      slate
      faded
      @click="router.push({ name: campanha.tela, params: { accountId } })"
    />
  </div>
</template>
