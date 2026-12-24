<script setup>
// #4143 — o botão de texto que abre e fecha um trecho logo abaixo (os lembretes
// prontos, a autorização da Meta), com a seta e o nome do que o toque faz.
defineProps({
  rotulo: { type: String, required: true },
  // O id do trecho que ele abre.
  controla: { type: String, required: true },
});
const aberto = defineModel({ type: Boolean, default: false });
</script>

<template>
  <button
    type="button"
    class="inline-flex items-center self-start gap-2 p-0 text-base font-medium bg-transparent min-h-11 text-n-blue-11 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand"
    :aria-expanded="aberto ? 'true' : 'false'"
    :aria-controls="controla"
    @click="aberto = !aberto"
  >
    {{ rotulo }}
    <span
      class="size-5"
      :class="aberto ? 'i-lucide-chevron-up' : 'i-lucide-chevron-down'"
      aria-hidden="true"
    />
  </button>
</template>
