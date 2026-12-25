<script setup>
import { I18nT } from 'vue-i18n';

// Os passos no celular da pessoa. `passos`: chaves de texto; o que ela toca entra
// em negrito no lugar de {onde} e {depois} (as chaves com _ONDE e _DEPOIS), e
// {menu} é o botão de três pontinhos do Android.
defineProps({ passos: { type: Array, required: true } });
const TRES_PONTINHOS = '⋮';
</script>

<template>
  <ol class="m-0 flex list-none flex-col gap-2 p-0">
    <li
      v-for="(passo, posicao) in passos"
      :key="passo"
      class="flex items-start gap-2 text-base text-n-slate-12"
    >
      <span
        class="grid size-6 shrink-0 place-items-center rounded-full bg-n-blue-3 text-sm font-semibold text-n-blue-11"
        aria-hidden="true"
      >
        {{ posicao + 1 }}
      </span>
      <I18nT :keypath="passo" tag="span" scope="global">
        <template #menu>
          <b class="font-semibold" aria-hidden="true">{{ TRES_PONTINHOS }}</b>
          <span class="sr-only">
            {{ $t('AUTONOMIA_GUIDE.NA_CONVERSA.WHATSAPP.TRES_PONTINHOS') }}
          </span>
        </template>
        <template #onde>
          <b class="font-semibold">{{ $t(`${passo}_ONDE`) }}</b>
        </template>
        <template #depois>
          <b class="font-semibold">{{ $t(`${passo}_DEPOIS`) }}</b>
        </template>
      </I18nT>
    </li>
  </ol>
</template>
