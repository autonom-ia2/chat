<script setup>
import TituloDaCena from '../TituloDaCena.vue';
import AcaoDaCena from './AcaoDaCena.vue';

// Uma etapa que deu certo. No slot, o próximo passo.
defineProps({
  titulo: { type: String, required: true },
  texto: { type: String, required: true },
});
</script>

<template>
  <div>
    <span
      class="mb-6 grid size-[4.5rem] place-items-center rounded-full bg-n-teal-9 text-white motion-safe:animate-fade-in-up max-md:baixa:mb-4 max-md:baixa:size-14 md:baixa:mb-4"
    >
      <span class="i-lucide-check size-9" aria-hidden="true" />
    </span>
    <TituloDaCena>{{ titulo }}</TituloDaCena>
    <p class="mb-0 mt-2 text-base text-n-slate-11">{{ texto }}</p>
    <AcaoDaCena v-if="$slots.default">
      <slot />
    </AcaoDaCena>
    <slot name="depois" />
  </div>
</template>
