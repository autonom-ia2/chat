<script setup>
// #3298 — bolha de mensagem de voz na prévia: microfone, ondas e duração (não toca).
// `nossa` = mensagem que a empresa manda (azul, à direita).
defineProps({
  nossa: { type: Boolean, default: false },
  duracao: { type: String, required: true },
  legenda: { type: String, default: '' },
});

const ONDAS = [
  'h-2',
  'h-4',
  'h-3',
  'h-5',
  'h-2',
  'h-4',
  'h-6',
  'h-3',
  'h-5',
  'h-2',
  'h-4',
  'h-3',
  'h-5',
  'h-2',
  'h-3',
  'h-4',
  'h-2',
];
</script>

<template>
  <div
    class="flex max-w-[85%] flex-col gap-1"
    :class="nossa ? 'self-end items-end' : 'self-start items-start'"
  >
    <div
      class="flex w-56 items-center gap-2 rounded-xl px-3 py-2"
      :class="
        nossa
          ? 'rounded-ee-sm bg-n-blue-9 text-white'
          : 'rounded-es-sm bg-n-solid-1 text-n-slate-12'
      "
    >
      <span class="i-lucide-mic size-4 shrink-0" aria-hidden="true" />
      <span class="flex flex-1 items-center gap-0.5" aria-hidden="true">
        <span
          v-for="(altura, indice) in ONDAS"
          :key="indice"
          class="w-1 rounded-full"
          :class="[altura, nossa ? 'bg-white/70' : 'bg-n-slate-8']"
        />
      </span>
      <span class="text-xs tabular-nums">{{ duracao }}</span>
    </div>
    <span v-if="legenda" class="px-1 text-sm text-n-slate-11">
      {{ legenda }}
    </span>
  </div>
</template>
