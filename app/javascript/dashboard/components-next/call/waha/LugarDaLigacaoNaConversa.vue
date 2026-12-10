<script setup>
// #3530 — o espaço da conversa onde o cartão da ligação dela aparece (lugarDaLigacao.js). Vazio, não ocupa nada.
// O fundo vem de quem o põe na conversa (o papel de parede da pele do WhatsApp, o mesmo da caixa de escrever), para
// não abrir uma faixa branca entre as mensagens e a caixa de escrever.
import { onBeforeUnmount, onMounted, useTemplateRef } from 'vue';
import { lugarNaConversa } from './lugarDaLigacao';

const lugar = useTemplateRef('lugar');

onMounted(() => {
  lugarNaConversa.value = lugar.value;
});
onBeforeUnmount(() => {
  if (lugarNaConversa.value === lugar.value) lugarNaConversa.value = null;
});
</script>

<template>
  <div ref="lugar" class="flex flex-col" data-lugar-da-ligacao />
</template>
