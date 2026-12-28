<script setup>
import { computed, ref } from 'vue';
import Button from 'dashboard/components-next/button/Button.vue';
import BotoesDaCampanha from './BotoesDaCampanha.vue';

// Uma linha do cartão "O que eu fiz" (`GuideExecucao`): o passo, quantas vezes ele se
// repetiu e, na mensagem mandada a um cliente, o texto que saiu.
const props = defineProps({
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

const TEXTO_LONGO = 300;
const longo = computed(() => (props.passo.texto || '').length > TEXTO_LONGO);
const inteiro = ref(false);
</script>

<template>
  <li class="flex items-start gap-2 text-sm break-words">
    <span class="size-4 shrink-0 mt-0.5" :class="icone" aria-hidden="true" />
    <div class="flex-1 min-w-0">
      <span v-if="falado" class="sr-only">{{ falado }}</span>
      <span :id="id">{{ passo.frase }}</span>
      <span
        v-if="vezes > 1"
        data-test="vezes"
        class="ms-1 whitespace-nowrap text-n-slate-11"
      >
        {{ $t('AUTONOMIA_GUIDE.DONE.TIMES', { count: vezes }) }}
      </span>
      <span v-if="situacao" data-test="situacao" class="block text-n-slate-11">
        {{ situacao }}
      </span>
      <template v-if="passo.texto">
        <blockquote
          data-test="texto"
          class="mt-2 mb-0 ps-3 border-s-2 border-n-strong text-n-slate-12 whitespace-pre-line"
          :class="{ 'line-clamp-6': longo && !inteiro }"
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
          class="min-h-11"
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
