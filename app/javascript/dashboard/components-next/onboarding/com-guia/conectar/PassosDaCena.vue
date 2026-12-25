<script setup>
import { I18nT } from 'vue-i18n';

// Os passos no celular da pessoa. `passos`: chaves de texto; o nome do que ela
// vai tocar entra em negrito no lugar de {onde}, {depois} e {fim} (as chaves com
// _ONDE, _DEPOIS e _FIM).
defineProps({ passos: { type: Array, required: true } });

// `$te` só olha o idioma do painel; sem tradução, a frase vem do inglês.
const RESERVA = 'en';
</script>

<template>
  <ol class="m-0 grid list-none gap-4 p-0 baixa:gap-3">
    <li
      v-for="(passo, posicao) in passos"
      :key="passo"
      class="flex items-start gap-2 text-base text-n-slate-12"
    >
      <span
        class="grid size-7 shrink-0 place-items-center rounded-full bg-n-blue-3 text-sm font-semibold text-n-blue-11"
        aria-hidden="true"
      >
        {{ posicao + 1 }}
      </span>
      <I18nT :keypath="passo" tag="span" scope="global" class="pt-0.5">
        <template #onde>
          <b class="font-semibold">{{ $t(`${passo}_ONDE`) }}</b>
        </template>
        <template
          v-if="$te(`${passo}_DEPOIS`) || $te(`${passo}_DEPOIS`, RESERVA)"
          #depois
        >
          <b class="font-semibold">{{ $t(`${passo}_DEPOIS`) }}</b>
        </template>
        <template
          v-if="$te(`${passo}_FIM`) || $te(`${passo}_FIM`, RESERVA)"
          #fim
        >
          <b class="whitespace-nowrap font-semibold">
            {{ $t(`${passo}_FIM`) }}
          </b>
        </template>
      </I18nT>
    </li>
  </ol>
</template>
