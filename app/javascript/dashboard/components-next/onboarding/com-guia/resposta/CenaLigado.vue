<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import { requestPushPermissions } from 'dashboard/helper/pushHelper';
import CenaFeita from '../conectar/CenaFeita.vue';
import LinkDaCena from '../conectar/LinkDaCena.vue';

// O agente atende todo mundo. Falta só ela saber quando ele precisa dela.
defineProps({
  agente: { type: String, required: true },
  empresa: { type: String, required: true },
});
const emit = defineEmits(['verConversas']);

const { t } = useI18n();
const texto = (chave, dados) =>
  t(`ONBOARDING_TRAIL.COM_GUIA.RESPOSTA.LIGADO.${chave}`, dados || {});

// O navegador só pergunta uma vez: já respondeu, segue para as conversas.
const pediu = ref(false);
const daParaAvisar =
  'serviceWorker' in navigator &&
  'PushManager' in window &&
  window.Notification?.permission === 'default' &&
  Boolean(window.chatwootConfig?.vapidPublicKey);
const falta = computed(() => daParaAvisar && !pediu.value);

const ligarAvisos = () => {
  requestPushPermissions({ onSuccess: () => {} });
  pediu.value = true;
};
</script>

<template>
  <CenaFeita
    :titulo="texto('TITULO', { empresa })"
    :texto="texto(falta ? 'TEXTO' : 'TEXTO_SEM_AVISO', { agente })"
  >
    <Button
      v-if="falta"
      lg
      class="!rounded-xl font-semibold"
      icon="i-lucide-bell"
      :label="texto('AVISOS')"
      @click="ligarAvisos"
    />
    <Button
      v-else
      lg
      class="!rounded-xl font-semibold"
      icon="i-lucide-arrow-right"
      trailing-icon
      :label="texto('VER')"
      @click="emit('verConversas')"
    />
    <template v-if="falta" #depois>
      <LinkDaCena
        class="mt-3"
        :rotulo="texto('VER')"
        @click="emit('verConversas')"
      />
    </template>
  </CenaFeita>
</template>
