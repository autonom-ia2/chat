<script setup>
// O botão principal dentro do topo escuro, igual ao de Canais. Com `href`, abre a rede em outra aba. No toque não há
// realce: ele ficaria preso, e o botão pareceria desligado.
defineProps({
  texto: { type: String, required: true },
  icone: { type: String, default: 'i-lucide-arrow-right' },
  href: { type: String, default: '' },
  indo: { type: Boolean, default: false },
});
</script>

<template>
  <component
    :is="href ? 'a' : 'button'"
    :type="href ? undefined : 'button'"
    :href="href || undefined"
    :target="href ? '_blank' : undefined"
    :rel="href ? 'noopener noreferrer' : undefined"
    :aria-busy="indo ? 'true' : undefined"
    class="inline-flex min-h-14 w-full shrink-0 items-center justify-center gap-2 rounded-xl border-0 bg-white px-6 text-lg font-semibold text-n-heroi no-underline transition [@media(hover:hover)]:hover:bg-white/90 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-white sm:w-auto"
  >
    {{ texto }}
    <span
      class="size-5 shrink-0"
      :class="indo ? 'i-lucide-loader-circle motion-safe:animate-spin' : icone"
      aria-hidden="true"
    />
  </component>
</template>
