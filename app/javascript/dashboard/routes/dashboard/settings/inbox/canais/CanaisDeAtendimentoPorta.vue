<script setup>
import { computed } from 'vue';
import { useAccount } from 'dashboard/composables/useAccount';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import CanaisDeAtendimentoPage from './CanaisDeAtendimentoPage.vue';
import InboxesIndex from '../Index.vue';

// #3614 — a porta de Configurações > Canais de atendimento: com canais_de_atendimento ligada, a lista nova; desligada,
// a lista de sempre ("Caixas de Entrada"), sem mudança nenhuma.
const { isCloudFeatureEnabled } = useAccount();
const listaNova = computed(() =>
  isCloudFeatureEnabled(FEATURE_FLAGS.CANAIS_DE_ATENDIMENTO)
);
</script>

<template>
  <CanaisDeAtendimentoPage v-if="listaNova" />
  <InboxesIndex v-else />
</template>
