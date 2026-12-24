<script setup>
// Uma frase grande no azul: enquanto o Guia procura a empresa e quando ele
// precisa que a pessoa conte o que ela faz.
defineProps({
  titulo: { type: String, required: true },
  texto: { type: String, required: true },
});
</script>

<template>
  <div class="text-center text-white">
    <h1
      class="mb-0 text-balance font-interDisplay text-5xl font-bold tracking-tight text-white motion-safe:animate-fade-in-up md:text-7xl max-md:baixa:text-4xl"
    >
      {{ titulo }}
    </h1>
    <p
      class="mb-0 mt-2 text-balance text-xl text-white/85 motion-safe:animate-fade-in-up md:text-2xl max-md:baixa:text-lg"
    >
      {{ texto }}
    </p>
  </div>
</template>
