<script setup>
// #3930 — "Está vendo o botão do chat no seu site? Então pode seguir": a saída de quem já vê o chat e o nosso servidor não.
import { useI18n } from 'vue-i18n';

defineProps({
  para: { type: Object, required: true },
});

const { t } = useI18n();
</script>

<template>
  <p
    class="flex flex-wrap items-center m-0 text-base gap-x-1.5 text-n-slate-11"
  >
    <span>
      {{ t('CANAIS_DE_ATENDIMENTO.CONECTAR.SITE.CODIGO.NAO_APARECEU.VENDO') }}
    </span>
    <router-link
      data-pode-seguir
      :to="para"
      class="inline-flex items-center px-1 -mx-1 text-base font-semibold underline rounded-lg text-start min-h-11 underline-offset-4 text-n-blue-11 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
    >
      {{
        t('CANAIS_DE_ATENDIMENTO.CONECTAR.SITE.CODIGO.NAO_APARECEU.PODE_SEGUIR')
      }}
    </router-link>
  </p>
</template>
