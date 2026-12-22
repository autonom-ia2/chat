<script setup>
// #4012 — o endereço do link do Direct. Quando não cabe numa linha, quebra antes do @, e o nome fica inteiro.
import { computed } from 'vue';

const props = defineProps({ endereco: { type: String, required: true } });
const partes = computed(() => {
  const corte = props.endereco.lastIndexOf('/') + 1;
  return [props.endereco.slice(0, corte), props.endereco.slice(corte)];
});
</script>

<template>
  <span>{{ partes[0] }}<wbr />{{ partes[1] }}</span>
</template>
