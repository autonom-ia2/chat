<script setup>
import { onMounted, ref } from 'vue';
import { useResizeObserver } from '@vueuse/core';
import Button from 'dashboard/components-next/button/Button.vue';
import BotoesDaCampanha from './BotoesDaCampanha.vue';

// Uma linha do cartão "O que eu fiz" (`GuideExecucao`): o passo, quantas vezes ele se
// repetiu e, na mensagem mandada a um cliente, o texto que saiu.
defineProps({
  id: { type: String, required: true },
  passo: { type: Object, required: true },
  vezes: { type: Number, default: 1 },
  icone: { type: String, required: true },
  situacao: { type: String, default: '' },
  // O desfecho para o leitor de tela, que não vê o ícone.
  falado: { type: String, default: '' },
  temBotao: { type: Boolean, default: false },
  cancelando: { type: Boolean, default: false },
  ocupado: { type: Boolean, default: false },
  erro: { type: String, default: '' },
});
defineEmits(['cancelar']);

// Seis linhas cabem; o botão só existe quando o texto passa delas de verdade.
const textoRef = ref(null);
const longo = ref(false);
const inteiro = ref(false);
const medir = () => {
  const el = textoRef.value;
  if (!el || inteiro.value) return;
  longo.value = el.scrollHeight > el.clientHeight + 1;
};
onMounted(medir);
useResizeObserver(textoRef, medir);
</script>

<template>
  <li class="flex items-start gap-2 text-sm break-words">
    <span class="size-4 shrink-0 mt-0.5" :class="icone" aria-hidden="true" />
    <div class="flex-1 min-w-0">
      <span v-if="falado" class="sr-only">{{ falado }}</span>
      <span :id="id">{{ passo.frase }}</span>
      <template v-if="vezes > 1">{{ ' ' }}</template>
      <span
        v-if="vezes > 1"
        data-test="vezes"
        class="whitespace-nowrap text-n-slate-11"
      >
        {{ $t('AUTONOMIA_GUIDE.DONE.TIMES', { count: vezes }) }}
      </span>
      <span v-if="situacao" data-test="situacao" class="block text-n-slate-11">
        {{ situacao }}
      </span>
      <template v-if="passo.texto">
        <blockquote
          ref="textoRef"
          data-test="texto"
          class="mt-2 mb-0 ps-3 border-s-2 border-n-strong text-n-slate-12 whitespace-pre-line"
          :class="{ 'line-clamp-6': !inteiro }"
        >
          {{ passo.texto }}
        </blockquote>
        <Button
          v-if="longo"
          :label="
            inteiro
              ? $t('AUTONOMIA_GUIDE.DONE.HIDE')
              : $t('AUTONOMIA_GUIDE.DONE.WHOLE_MESSAGE')
          "
          :aria-expanded="inteiro ? 'true' : 'false'"
          class="-mb-3 min-h-11"
          link
          @click="inteiro = !inteiro"
        />
      </template>
      <BotoesDaCampanha
        v-if="temBotao"
        :campanha="passo.campanha"
        :cancelando="cancelando"
        :ocupado="ocupado"
        :descrita="id"
        @cancelar="$emit('cancelar')"
      />
      <p v-if="erro" role="alert" class="mt-1 mb-0 text-sm text-n-ruby-11">
        {{ erro }}
      </p>
    </div>
  </li>
</template>
