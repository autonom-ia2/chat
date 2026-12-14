<script setup>
// O lugar da foto enquanto ela não carrega (#3366), pela proporção dela. Sem isso o balão ficava sem largura, a legenda
// saía com uma letra por linha e a conversa mudava de altura de uma vez. Sem as medidas no anexo, sai deitada (4:3).
// O tamanho na tela vem das classes de quem usa, as mesmas da foto.
import { computed } from 'vue';

const props = defineProps({
  largura: { type: Number, default: null },
  altura: { type: Number, default: null },
});

const medidas = computed(() =>
  props.largura && props.altura ? [props.largura, props.altura] : [330, 248]
);
</script>

<template>
  <svg
    :width="medidas[0]"
    :height="medidas[1]"
    :viewBox="`0 0 ${medidas[0]} ${medidas[1]}`"
    class="block bg-[#0A0A0A]/5 dark:bg-white/5"
    aria-hidden="true"
    data-lugar-da-foto
  />
</template>
