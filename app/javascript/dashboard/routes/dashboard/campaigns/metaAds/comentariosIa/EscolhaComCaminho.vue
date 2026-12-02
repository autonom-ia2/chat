<script setup>
// Um cartão de escolha com o caminho da pessoa em etapas. Dá para marcar mais de um.
defineProps({
  marcado: { type: Boolean, required: true },
  icone: { type: String, required: true },
  titulo: { type: String, required: true },
  texto: { type: String, required: true },
  // [{ icon, label }]
  caminho: { type: Array, required: true },
});
</script>

<template>
  <button
    type="button"
    role="checkbox"
    :aria-checked="marcado"
    class="group flex w-full flex-col gap-4 rounded-2xl border-0 p-4 text-start ring-inset transition focus-visible:outline-none disabled:cursor-not-allowed disabled:!opacity-100 disabled:hover:bg-n-solid-1 focus-visible:ring-2 focus-visible:ring-n-brand sm:p-5"
    :class="
      marcado
        ? 'bg-n-blue-2 ring-2 ring-n-blue-9'
        : 'bg-n-solid-1 ring-1 ring-n-weak hover:bg-n-alpha-1'
    "
  >
    <span class="flex w-full items-start gap-3">
      <span
        class="flex size-10 shrink-0 items-center justify-center rounded-xl group-disabled:opacity-60"
        :class="
          marcado ? 'bg-n-blue-9 text-white' : 'bg-n-alpha-2 text-n-slate-11'
        "
        aria-hidden="true"
      >
        <span class="size-5" :class="icone" />
      </span>
      <span class="flex min-w-0 flex-1 flex-col gap-0.5">
        <span class="text-base font-semibold text-n-slate-12">{{
          titulo
        }}</span>
        <span class="text-sm leading-6 text-n-slate-11">{{ texto }}</span>
      </span>
      <span
        class="mt-1 flex size-5 shrink-0 items-center justify-center rounded-md group-disabled:opacity-60"
        :class="
          marcado
            ? 'bg-n-blue-9 text-white'
            : 'ring-2 ring-inset ring-n-slate-7'
        "
        aria-hidden="true"
      >
        <span v-if="marcado" class="i-lucide-check size-3" />
      </span>
    </span>
    <span
      class="flex flex-wrap items-center gap-x-1.5 gap-y-2 group-disabled:opacity-60 sm:gap-x-2 sm:ps-[3.25rem]"
    >
      <template v-for="(parte, lugar) in caminho" :key="parte.label">
        <span
          v-if="lugar"
          class="i-lucide-arrow-right size-4 shrink-0 text-n-slate-9"
          aria-hidden="true"
        />
        <span
          class="inline-flex items-center gap-1.5 rounded-full bg-n-solid-1 px-2.5 py-1 text-sm font-medium text-n-slate-12 ring-1 ring-inset ring-n-weak"
        >
          <span
            class="hidden size-4 text-n-slate-11 sm:block"
            :class="parte.icon"
            aria-hidden="true"
          />
          {{ parte.label }}
        </span>
      </template>
    </span>
  </button>
</template>
