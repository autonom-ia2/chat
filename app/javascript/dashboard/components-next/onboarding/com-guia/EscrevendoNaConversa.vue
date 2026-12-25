<script setup>
import { useI18n } from 'vue-i18n';

// Os três pontinhos do agente que está escrevendo.
const { t } = useI18n();
</script>

<template>
  <p
    class="mb-0 flex h-11 items-center gap-1 self-end rounded-2xl rounded-ee bg-n-blue-3 px-4"
  >
    <span class="sr-only">
      {{ t('ONBOARDING_TRAIL.COM_GUIA.AGENTE.ESCREVENDO') }}
    </span>
    <span
      v-for="ponto in 3"
      :key="ponto"
      class="size-1.5 rounded-full bg-n-slate-11 motion-safe:animate-pulse"
      aria-hidden="true"
    />
  </p>
</template>
