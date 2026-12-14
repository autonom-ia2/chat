<script setup>
// #3669 — o cartão branco das partes do canal conectado: título, uma linha de apoio e o conteúdo. O `principal` é a
// pergunta da parte: título maior, para o olho começar por ele.
defineProps({
  titulo: { type: String, required: true },
  apoio: { type: String, default: '' },
  principal: { type: Boolean, default: false },
});
</script>

<template>
  <section
    class="flex flex-col gap-5 p-5 shadow-sm rounded-2xl bg-n-solid-1 ring-1 ring-inset ring-n-weak dark:ring-n-slate-6 sm:p-6"
  >
    <header class="flex flex-col gap-1">
      <h3
        class="m-0 font-semibold text-n-slate-12"
        :class="principal ? 'text-xl sm:text-2xl' : 'text-lg'"
      >
        {{ titulo }}
      </h3>
      <p
        v-if="apoio"
        class="m-0 text-n-slate-11"
        :class="principal ? 'text-base' : 'text-sm'"
      >
        {{ apoio }}
      </p>
    </header>
    <slot />
  </section>
</template>
