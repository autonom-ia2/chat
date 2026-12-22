<script setup>
// #4012 — os dois conjuntos lado a lado (no celular, um embaixo do outro): o que está no Instagram e o que está aqui. Cada um
// com o próprio botão.
import BotaoDaJornada from '../../canais/conectar/BotaoDaJornada.vue';
import ListaDePerguntas from './ListaDePerguntas.vue';

defineProps({
  // Dois: { chave ('la' | 'daqui'), titulo, perguntas, botao }
  conjuntos: { type: Array, required: true },
  // '' | 'la' | 'daqui': o botão que está esperando a resposta.
  esperando: { type: String, default: '' },
});
const emit = defineEmits(['escolher']);
</script>

<template>
  <div class="grid gap-3 sm:grid-cols-2">
    <div
      v-for="conjunto in conjuntos"
      :key="conjunto.chave"
      :data-conjunto="conjunto.chave"
      class="flex flex-col min-w-0 gap-3 p-4 rounded-xl ring-1 ring-inset ring-n-slate-7"
    >
      <h4 class="m-0 text-sm font-semibold text-n-slate-12">
        {{ conjunto.titulo }}
      </h4>
      <ListaDePerguntas :perguntas="conjunto.perguntas" pequena />
      <BotaoDaJornada
        class="w-full mt-auto !px-3 !text-sm"
        :secundario="conjunto.chave === 'daqui'"
        :rotulo="conjunto.botao"
        :carregando="esperando === conjunto.chave"
        :disabled="Boolean(esperando)"
        @click="emit('escolher', conjunto.chave)"
      />
    </div>
  </div>
</template>
