<script setup>
// Uma linha para tocar: o que é, para que serve, e a seta.
defineProps({
  icone: { type: String, required: true },
  titulo: { type: String, required: true },
  texto: { type: String, required: true },
  baixa: { type: Boolean, default: false },
});
</script>

<template>
  <button
    type="button"
    class="flex w-full items-center gap-2 border border-solid border-n-weak bg-n-solid-1 px-4 text-start hover:border-n-slate-7 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-brand dark:border-n-strong dark:bg-n-solid-2"
    :class="
      baixa
        ? 'min-h-14 rounded-xl py-2'
        : 'min-h-16 rounded-2xl py-3 md:min-h-20 md:px-6 md:py-4 md:baixa:min-h-[4.5rem] md:baixa:py-3'
    "
  >
    <span
      class="size-5 shrink-0 text-n-slate-11"
      :class="icone"
      aria-hidden="true"
    />
    <span class="min-w-0 flex-1 text-[0.9375rem] leading-5 text-n-slate-11">
      <b
        class="block font-semibold text-n-slate-12"
        :class="baixa ? 'text-base leading-5' : 'text-lg leading-6'"
      >
        {{ titulo }}
      </b>
      {{ texto }}
    </span>
    <span
      class="i-lucide-chevron-right size-5 shrink-0 text-n-blue-11 rtl:rotate-180"
      aria-hidden="true"
    />
  </button>
</template>
