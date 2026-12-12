<script setup>
// #3669 — "Como o cliente vê": o chat aberto, com a cor, o título, a frase e o tempo de resposta, e as perguntas de antes de
// conversar quando estão ligadas. Embaixo, o botão no canto escolhido, redondo ou com o texto. Só desenho: nada aqui envia.
import { computed } from 'vue';

const props = defineProps({
  cor: { type: String, default: '' },
  titulo: { type: String, default: '' },
  frase: { type: String, default: '' },
  tempo: { type: String, default: '' },
  logo: { type: String, default: '' },
  nome: { type: String, default: '' },
  perguntar: { type: Boolean, default: false },
  mensagem: { type: String, default: '' },
  perguntas: { type: Array, default: () => [] }, // rótulos das perguntas ligadas
  posicao: { type: String, default: 'right' },
  jeito: { type: String, default: 'standard' },
  textoDoBotao: { type: String, default: '' },
  // O botão desenhado aqui ainda não está no site: só depois do código novo colado.
  botaoSoComCodigoNovo: { type: Boolean, default: false },
  // O texto novo não salvou: a prévia o mostra, e avisa que no site ainda está o de antes.
  textoNaoSalvo: { type: Boolean, default: false },
});

const corDoChat = computed(() => props.cor || '#1f93ff');
// A cor do canal é da pessoa: é o único valor que não sai do Tailwind.
const fundo = computed(() => ({ backgroundColor: corDoChat.value }));
const comTexto = computed(
  () => props.jeito === 'expanded_bubble' && props.textoDoBotao
);
</script>

<template>
  <div
    class="flex flex-col gap-3 p-4 rounded-2xl bg-n-alpha-1 ring-1 ring-inset ring-n-weak dark:ring-n-slate-6"
    data-previa-do-chat
  >
    <p class="m-0 text-sm font-semibold text-n-slate-11">
      {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.PREVIA.TITULO') }}
    </p>
    <div
      class="overflow-hidden shadow-lg rounded-2xl bg-white ring-1 ring-slate-200"
      aria-hidden="true"
    >
      <div class="flex flex-col gap-1 px-5 py-4 text-white" :style="fundo">
        <div v-if="logo || nome" class="flex items-center gap-2 mb-1">
          <img
            v-if="logo"
            :src="logo"
            alt=""
            class="object-cover rounded-full size-7 bg-white/20"
          />
          <span class="text-sm font-medium text-white/90 truncate">
            {{ nome }}
          </span>
        </div>
        <p class="m-0 text-lg font-semibold leading-snug break-words">
          {{
            titulo || $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.PREVIA.SEM_TITULO')
          }}
        </p>
        <p v-if="frase" class="m-0 text-sm text-white/90 break-words">
          {{ frase }}
        </p>
        <p v-if="tempo" class="m-0 mt-1 text-xs text-white/80">
          {{ tempo }}
        </p>
      </div>
      <div class="flex flex-col gap-2 p-4 text-slate-900">
        <template v-if="perguntar">
          <p
            v-if="mensagem"
            class="px-3 py-2 m-0 text-sm rounded-xl ring-1 ring-slate-200 break-words"
          >
            {{ mensagem }}
          </p>
          <span
            v-for="pergunta in perguntas"
            :key="pergunta"
            class="px-3 py-2 text-sm rounded-lg ring-1 ring-slate-300 text-slate-600"
          >
            {{ pergunta }}
          </span>
          <span
            class="px-3 py-2 mt-1 text-sm font-semibold text-center text-white rounded-lg"
            :style="fundo"
          >
            {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.PREVIA.COMECAR') }}
          </span>
        </template>
        <span
          v-else
          class="px-3 py-2 text-sm rounded-lg ring-1 ring-slate-300 text-slate-600"
        >
          {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.PREVIA.ESCREVA') }}
        </span>
      </div>
    </div>
    <p
      v-if="textoNaoSalvo"
      class="flex items-start gap-2 m-0 text-xs text-n-amber-11"
      data-texto-nao-salvo
    >
      <span
        class="i-lucide-circle-alert size-3.5 shrink-0 mt-0.5"
        aria-hidden="true"
      />
      {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.PREVIA.TEXTO_NAO_SALVO') }}
    </p>
    <p
      v-if="botaoSoComCodigoNovo"
      class="flex items-start gap-2 m-0 text-xs text-n-amber-11"
      data-botao-so-com-codigo-novo
    >
      <span
        class="i-lucide-refresh-cw size-3.5 shrink-0 mt-0.5"
        aria-hidden="true"
      />
      {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.PREVIA.BOTAO_SO_COM_CODIGO') }}
    </p>
    <div
      class="flex"
      :class="posicao === 'left' ? 'justify-start' : 'justify-end'"
      aria-hidden="true"
      data-botao-da-previa
    >
      <span
        class="inline-flex items-center justify-center gap-2 text-white shadow-lg rounded-full h-12"
        :class="comTexto ? 'px-5' : 'w-12'"
        :style="fundo"
      >
        <span class="i-lucide-message-circle size-5" />
        <span v-if="comTexto" class="text-sm font-semibold">
          {{ textoDoBotao }}
        </span>
      </span>
    </div>
  </div>
</template>
