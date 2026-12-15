<script setup>
// #3911 — um assunto que nasce fechado (ou aberto, com `aberta`): o rótulo com a seta abre e fecha o que vem no slot.
import { ref, useId } from 'vue';

const props = defineProps({
  rotulo: { type: String, required: true },
  aberta: { type: Boolean, default: false },
});

const aberto = ref(props.aberta);
const id = useId();
</script>

<template>
  <div class="flex flex-col gap-2">
    <button
      type="button"
      data-mostrar-mais
      :aria-expanded="aberto"
      :aria-controls="id"
      class="inline-flex items-center self-start gap-1.5 px-1 -ms-1 text-base font-semibold text-start underline rounded-lg min-h-11 text-n-blue-11 underline-offset-4 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
      @click="aberto = !aberto"
    >
      {{ rotulo }}
      <span
        class="size-5"
        :class="aberto ? 'i-lucide-chevron-up' : 'i-lucide-chevron-down'"
        aria-hidden="true"
      />
    </button>
    <div
      v-if="aberto"
      :id="id"
      class="flex flex-col gap-2 p-4 rounded-2xl bg-n-alpha-1 ring-1 ring-inset ring-n-weak sm:p-5"
    >
      <slot />
    </div>
  </div>
</template>
