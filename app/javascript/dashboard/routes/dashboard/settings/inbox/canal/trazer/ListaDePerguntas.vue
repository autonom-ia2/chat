<script setup>
// #4012 — as perguntas prontas para ler, uma por linha.
defineProps({
  perguntas: { type: Array, required: true },
  pequena: { type: Boolean, default: false },
});
</script>

<template>
  <ul
    class="flex flex-col p-0 m-0 list-none divide-y divide-n-weak text-n-slate-12"
    :class="pequena ? 'text-sm' : 'text-base'"
    data-lista-de-perguntas
  >
    <li
      v-for="(pergunta, indice) in perguntas"
      :key="`${indice}-${pergunta}`"
      class="py-3 first:pt-0 last:pb-0 [overflow-wrap:anywhere]"
    >
      {{ pergunta }}
    </li>
  </ul>
</template>
