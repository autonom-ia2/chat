<script setup>
import { computed, onBeforeUnmount } from 'vue';
import CartaoDoWhatsapp from './na-conversa/CartaoDoWhatsapp.vue';

// #4253 — o ponto em que a mão da pessoa é necessária, dentro da conversa: o Guia
// faz o resto. O servidor diz o tipo (`Autonomia::Guide::NaConversa`), e cada tipo
// tem o cartão dele aqui. O primeiro é ler o QR Code do WhatsApp.
const props = defineProps({
  // { tipo, reaberta, ...o que o cartão daquele tipo recebe }
  cartao: { type: Object, required: true },
});
// `saiu`: a conversa saiu da tela. Na volta, o cartão não refaz o pedido sozinho.
const emit = defineEmits(['mudou', 'saiu']);

const CARTOES = { whatsapp: CartaoDoWhatsapp };
const componente = computed(() => CARTOES[props.cartao.tipo]);
const dados = computed(() => {
  const { tipo, ...resto } = props.cartao;
  return resto;
});
onBeforeUnmount(() => emit('saiu'));
</script>

<template>
  <div class="empty:hidden">
    <component
      :is="componente"
      v-if="componente"
      v-bind="dados"
      @mudou="emit('mudou')"
    />
  </div>
</template>
