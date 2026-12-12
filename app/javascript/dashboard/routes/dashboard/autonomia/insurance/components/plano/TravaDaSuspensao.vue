<script setup>
import { useI18n } from 'vue-i18n';
import { usePlanoDaCotacao } from './usePlanoDaCotacao';

// #3719 PR 3c — o corpo da aba com a Cotação suspensa: tudo continua à vista para ler, mas o que grava (criar o agente,
// conectar, trocar a senha, salvar) fica desligado, com o cadeado e a frase do porquê. Botão que leva a um erro seria
// beco sem saída: o caminho de volta está no aviso do topo ("Fale com a gente"). O servidor recusa do mesmo jeito.
const { t } = useI18n();
const { bloqueada } = usePlanoDaCotacao();
</script>

<template>
  <div v-if="bloqueada" data-trava-da-suspensao class="flex flex-col gap-4">
    <p
      class="flex items-center gap-2 m-0 text-base font-medium text-n-slate-11"
    >
      <span class="i-lucide-lock size-4 shrink-0" aria-hidden="true" />
      {{ t('INSURANCE.PLANO.SUSPENSA.TRAVA') }}
    </p>
    <fieldset disabled class="min-w-0 p-0 m-0 border-0">
      <slot />
    </fieldset>
  </div>
  <slot v-else />
</template>
