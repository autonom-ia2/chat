<script setup>
import { computed } from 'vue';

// #4085 — o pedido literal do cartão. A mensagem que o cliente recebe fica separada do resto e no tom do texto principal:
// é o que a pessoa mais precisa conferir.
const props = defineProps({
  descricao: { type: Object, required: true },
});

// O detalhe já termina com as mensagens, para quem o lê inteiro. O cartão antigo não diz quais são, e segue num texto só.
const partes = computed(() => {
  const { detalhe, mensagens = [] } = props.descricao;
  const fim = mensagens.map(m => `\n${m.titulo}:\n${m.texto}`).join('\n');
  if (!fim || !detalhe.endsWith(fim))
    return { resumo: [detalhe], mensagens: [] };
  const antes = detalhe.slice(0, detalhe.length - fim.length).trim();
  return { resumo: antes ? antes.split('\n\n') : [], mensagens };
});
</script>

<template>
  <div class="flex flex-col gap-4 text-sm break-words text-n-slate-11">
    <p
      v-for="bloco in partes.resumo"
      :key="bloco"
      class="mb-0 text-sm whitespace-pre-line"
    >
      {{ bloco }}
    </p>
    <div
      v-for="mensagem in partes.mensagens"
      :key="mensagem.titulo"
      data-mensagem
    >
      <p class="mb-0 text-sm">{{ `${mensagem.titulo}:` }}</p>
      <p class="mb-0 text-sm whitespace-pre-line text-n-slate-12">
        {{ mensagem.texto }}
      </p>
    </div>
  </div>
</template>
