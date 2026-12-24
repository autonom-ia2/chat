<script setup>
// Uma ação de um seguro: o ícone, o que ela faz e, embaixo, o telefone quando há um.
defineProps({
  icone: { type: String, required: true },
  titulo: { type: String, required: true },
  detalhe: { type: String, default: '' },
  forte: { type: Boolean, default: false },
  href: { type: String, default: '' },
  fora: { type: Boolean, default: false },
});
</script>

<template>
  <a
    :href="href"
    :target="fora ? '_blank' : undefined"
    :rel="fora ? 'noopener noreferrer' : undefined"
    class="flex min-h-14 w-full items-center gap-2 rounded-xl px-4 py-3 text-start no-underline ring-1 ring-inset transition focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-[var(--brand)]"
    :class="
      forte
        ? 'bg-[var(--brand-fill)] text-[var(--brand-on)] ring-[var(--brand)] hover:shadow-md'
        : 'bg-bk-field text-bk-strong ring-bk-line-field hover:bg-bk-hover'
    "
  >
    <span class="flex w-8 shrink-0 justify-center" aria-hidden="true">
      <span :class="icone" class="size-6" />
    </span>
    <span class="flex min-w-0 flex-col">
      <span class="text-base font-semibold leading-snug">{{ titulo }}</span>
      <span v-if="detalhe" class="text-base leading-snug tabular-nums">
        {{ detalhe }}
      </span>
    </span>
  </a>
</template>
