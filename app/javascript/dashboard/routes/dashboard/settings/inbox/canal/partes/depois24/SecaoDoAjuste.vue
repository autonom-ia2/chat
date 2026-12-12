<script setup>
// #3669 (régua de 11/12) — um ajuste dentro do cartão que o abriu: título e apoio, sem casca de cartão própria, para os
// ajustes não virarem uma pilha de cartões do mesmo peso da frente.
defineProps({
  titulo: { type: String, required: true },
  apoio: { type: String, default: '' },
});
</script>

<template>
  <section class="flex flex-col gap-4 py-5 first:pt-4 last:pb-1">
    <header class="flex flex-col gap-1">
      <h4 class="m-0 text-base font-semibold text-n-slate-12">{{ titulo }}</h4>
      <p v-if="apoio" class="m-0 text-sm text-n-slate-11">{{ apoio }}</p>
    </header>
    <slot />
  </section>
</template>
