<script setup>
import { useId } from 'vue';

// #2898 — um cartão de "Ajustar renovações": uma pergunta e a resposta dela. O
// título nomeia a região e o grupo de escolha de dentro (`rotuloId`).
defineProps({
  titulo: { type: String, required: true },
  marca: { type: String, required: true },
  apoio: { type: String, default: '' },
});

const rotuloId = useId();
</script>

<template>
  <section
    :data-carteira="marca"
    :aria-labelledby="rotuloId"
    class="flex flex-col min-w-0 gap-4 p-4 border shadow-sm rounded-2xl border-n-weak bg-n-solid-1 md:p-6"
  >
    <div class="flex flex-col gap-2">
      <h2
        :id="rotuloId"
        class="m-0 text-xl font-semibold tracking-tight text-n-slate-12"
      >
        {{ titulo }}
      </h2>
      <p v-if="apoio" class="m-0 text-base text-n-slate-11">{{ apoio }}</p>
    </div>
    <slot :rotulo-id="rotuloId" />
  </section>
</template>
