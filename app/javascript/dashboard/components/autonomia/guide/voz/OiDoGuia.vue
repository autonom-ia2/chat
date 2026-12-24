<script setup>
import { usePrimeiroNome } from './usePrimeiroNome';

// O painel vazio com a voz ligada (#4086): uma saudação e um exemplo do que dá para pedir.
const nome = usePrimeiroNome();
</script>

<template>
  <div data-oi-do-guia class="my-auto text-center">
    <h3 class="mb-0 text-2xl font-semibold leading-8 text-n-slate-12">
      {{
        nome
          ? $t('GUIA_VOZ.PAINEL.OI', { nome })
          : $t('GUIA_VOZ.PAINEL.OI_SEM_NOME')
      }}
    </h3>
    <p class="mt-2 mb-0 text-base text-n-slate-11">
      {{ $t('GUIA_VOZ.PAINEL.O_QUE_FAZER') }}
    </p>
    <p class="mt-2 mb-0 text-base text-n-slate-11">
      {{ $t('GUIA_VOZ.PAINEL.EXEMPLO') }}
    </p>
  </div>
</template>
