<script setup>
// O botão principal da janela, a largura toda.
defineProps({
  texto: { type: String, required: true },
  icone: { type: String, required: true },
  indo: { type: Boolean, default: false },
});
</script>

<template>
  <button
    type="button"
    :aria-busy="indo ? 'true' : undefined"
    class="inline-flex min-h-14 w-full items-center justify-center gap-2 rounded-xl border-0 bg-n-blue-10 px-6 text-lg font-semibold text-white transition hover:enabled:brightness-110 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-blue-11"
  >
    {{ texto }}
    <span
      class="size-5 shrink-0"
      :class="indo ? 'i-lucide-loader-circle motion-safe:animate-spin' : icone"
      aria-hidden="true"
    />
  </button>
</template>
