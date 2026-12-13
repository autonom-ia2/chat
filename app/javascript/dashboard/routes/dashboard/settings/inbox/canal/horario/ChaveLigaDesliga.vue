<script setup>
// #3669 — a chave de ligar e desligar das partes do canal: o desenho do esboço (44 × 24 px), com a área de toque de
// 44 px. Quem só pode ver enxerga a posição, com a chave travada e a palavra "Ligada/Desligada", no mesmo desenho da
// chave das outras partes (ChaveDaParte, #3790).
defineProps({
  ligada: { type: Boolean, required: true },
  rotulo: { type: String, required: true },
  descritaPor: { type: String, default: undefined },
  travada: { type: Boolean, default: false },
  soVer: { type: Boolean, default: false },
  ocupada: { type: Boolean, default: false },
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
    class="relative inline-flex items-center justify-center gap-2 rounded-full shrink-0 min-h-11 min-w-11 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-blue-11 disabled:cursor-not-allowed disabled:opacity-100 group"
    @click="emit('alternar', !ligada)"
  >
    <span
      v-if="soVer"
      data-estado-da-chave
      class="text-sm font-medium text-n-slate-11"
      aria-hidden="true"
    >
      {{
        ligada
          ? $t('CANAIS_DE_ATENDIMENTO.CANAL.QUEM_ATENDE.LIGADA')
          : $t('CANAIS_DE_ATENDIMENTO.CANAL.QUEM_ATENDE.DESLIGADA')
      }}
    </span>
    <span
      class="relative block h-6 transition-colors duration-200 rounded-full w-11"
      :class="[
        // #3850: no celular, quem só vê lê só a palavra; a chave travada ao lado espremia o título da linha.
        { 'max-md:hidden': soVer },
        soVer
          ? ligada
            ? 'bg-n-slate-10'
            : 'bg-n-slate-5'
          : travada
            ? ligada
              ? 'bg-n-blue-8'
              : 'bg-n-slate-5'
            : ligada
              ? 'bg-n-blue-9'
              : 'bg-n-slate-7',
      ]"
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
