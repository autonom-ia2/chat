<script setup>
// #3669 — o cartão branco das partes do canal conectado: título, uma linha de apoio e o conteúdo.
defineProps({
  titulo: { type: String, required: true },
  apoio: { type: String, default: '' },
});
</script>

<template>
  <section
    class="flex flex-col gap-5 p-5 shadow-sm rounded-2xl bg-n-solid-1 ring-1 ring-inset ring-n-weak dark:ring-n-slate-6 sm:p-6"
  >
    <header class="flex flex-col gap-1">
      <h3 class="m-0 text-lg font-semibold text-n-slate-12">{{ titulo }}</h3>
      <p v-if="apoio" class="m-0 text-sm text-n-slate-11">{{ apoio }}</p>
    </header>
    <slot />
  </section>
</template>
