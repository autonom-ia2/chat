<script setup>
// #3901 — enquanto a lista nova carrega do zero (troca de período, de status ou de aba), o
// lugar das conversas mostra o desenho de 5 linhas em cinza, no lugar de uma lista em branco
// com um giro no topo. O leitor de tela ouve "Carregando…" uma vez.
import { useI18n } from 'vue-i18n';

const { t } = useI18n();
const LINHAS = 5;
</script>

<template>
  <div data-esqueleto-da-lista role="status" aria-busy="true">
    <span class="sr-only">{{
      t('LISTA_DE_CONVERSAS.CONVERSA_VAZIA.CARREGANDO')
    }}</span>
    <div
      v-for="linha in LINHAS"
      :key="linha"
      aria-hidden="true"
      class="flex gap-3 px-4 py-3 border-b border-n-weak animate-pulse"
    >
      <span class="rounded-full size-8 shrink-0 bg-n-alpha-2" />
      <span class="flex flex-col flex-1 gap-2 pt-1">
        <span class="w-2/5 h-3 rounded bg-n-alpha-2" />
        <span class="w-4/5 h-3 rounded bg-n-alpha-2" />
        <span class="w-1/3 h-2.5 rounded bg-n-alpha-2" />
      </span>
    </div>
  </div>
</template>
