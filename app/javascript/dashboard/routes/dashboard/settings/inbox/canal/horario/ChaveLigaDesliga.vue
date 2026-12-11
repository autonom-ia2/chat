<script setup>
// #3669 — a chave de ligar e desligar das partes do canal: o desenho do esboço (44 × 24 px), com a área de toque de
// 44 px. Quem só pode ver enxerga a posição, com a chave travada.
defineProps({
  ligada: { type: Boolean, required: true },
  rotulo: { type: String, required: true },
  descritaPor: { type: String, default: undefined },
  travada: { type: Boolean, default: false },
  ocupada: { type: Boolean, default: false },
  // O rótulo dentro do botão: tocar na frase também liga e desliga (no celular, a pessoa toca no texto).
  rotuloVisivel: { type: Boolean, default: false },
});

const emit = defineEmits(['alternar']);
</script>

<template>
  <button
    type="button"
    role="switch"
    :aria-checked="ligada"
    :aria-label="rotulo"
    :aria-describedby="descritaPor"
    :aria-busy="ocupada || undefined"
    :disabled="travada"
    data-chave
    class="relative inline-flex items-center justify-center gap-3 shrink-0 min-h-11 min-w-11 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-blue-11 disabled:cursor-not-allowed group"
    :class="rotuloVisivel ? 'rounded-lg px-1 -mx-1' : 'rounded-full'"
    @click="emit('alternar', !ligada)"
  >
    <span
      v-if="rotuloVisivel"
      class="text-sm font-medium text-start text-n-slate-12"
      aria-hidden="true"
    >
      {{ rotulo }}
    </span>
    <span
      class="relative block h-6 transition-colors duration-200 rounded-full w-11"
      :class="
        travada
          ? ligada
            ? 'bg-n-blue-8'
            : 'bg-n-slate-8'
          : ligada
            ? 'bg-n-blue-9'
            : 'bg-n-slate-7'
      "
      aria-hidden="true"
    >
      <span
        class="absolute top-0.5 size-5 rounded-full bg-white shadow-sm transition-transform duration-200 ltr:left-0.5 rtl:right-0.5"
        :class="
          ligada ? 'ltr:translate-x-5 rtl:-translate-x-5' : 'translate-x-0'
        "
      />
    </span>
  </button>
</template>
