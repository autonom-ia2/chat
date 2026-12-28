<script setup>
import { computed } from 'vue';
import MessageFormatter from 'shared/helpers/MessageFormatter.js';
import GuideGrafico from './GuideGrafico.vue';
import { pedacosDaResposta } from './graficosNaResposta';

// A fala do Guia (#3184): o texto num cartão sem bico, com o ícone do Guia ao
// lado, e cada gráfico num cartão próprio na largura toda (#3158, B8a: no
// lugar do marcador que o modelo escreveu; o que ficou sem marcador vai para o
// fim, `pedacosDaResposta`).
//
// Sem bico e sem o nome em cima de cada fala: balão com bico é conversa com
// gente de verdade (a da cliente, no WhatsApp, fica ao lado). O nome continua
// para o leitor de tela.
const props = defineProps({
  message: {
    type: Object,
    required: true,
  },
  graficos: {
    type: Array,
    default: () => [],
  },
  senderName: {
    type: String,
    default: '',
  },
  // #3191 — o Copiloto da equipe fala com a foto do agente no lugar do ícone
  // do Guia. Sem foto, fica o ícone.
  foto: {
    type: String,
    default: '',
  },
  // #4083 — o Guia ainda está escrevendo: a bolinha vai colada na última letra.
  escrevendo: {
    type: Boolean,
    default: false,
  },
});

const pedacos = computed(() =>
  pedacosDaResposta(props.message?.content, props.graficos)
);

// A bolinha entra no texto, e não como enfeite do cartão: assim ela fica depois da
// última letra em parágrafo, lista ou lista dentro de lista. Ela não ocupa largura:
// senão empurraria a palavra para a linha de baixo, e a palavra voltaria quando o
// texto seguisse. O espaço da marca é só para o formatador: colado na letra, o
// último negrito ou link leria a marca como parte dele.
const MARCA = '\u00a0\u2060';
const BOLINHA =
  '\u2060<span aria-hidden="true" class="relative -top-px left-1 inline-block w-0 whitespace-nowrap text-[0.7em] text-n-brand">●</span>';

// A tabela que o modelo escreve: cada linha separada, título no lado da coluna e
// respiro antes do parágrafo seguinte. Larga demais, rola dentro do cartão.
const TABELA = [
  'overflow-x-auto [&_table]:w-full [&_table]:my-3 [&_table:first-child]:mt-0 [&_table:last-child]:mb-0 [&_table]:border-collapse [&_table]:text-sm [&_table]:leading-5',
  '[&_th]:text-start [&_th]:align-bottom [&_th]:font-medium [&_th]:text-n-slate-11 [&_td]:align-top [&_td_a]:text-sm',
  '[&_th]:py-2 [&_th]:ps-0 [&_th]:pe-4 [&_th:last-child]:pe-0 [&_td]:py-2 [&_td]:ps-0 [&_td]:pe-4 [&_td:last-child]:pe-0',
  '[&_tr]:border-b [&_tr]:border-n-weak [&_tbody_tr:last-child]:border-b-0',
];

const formatar = texto => {
  const { formattedMessage } = new MessageFormatter(
    props.escrevendo ? `${texto}${MARCA}` : texto
  );
  // O valor não se parte: "R$" numa linha e o número na outra.
  return formattedMessage.replace(MARCA, BOLINHA).replaceAll('R$ ', 'R$\u00a0');
};
</script>

<template>
  <div class="flex items-start gap-2 w-full" data-resposta>
    <img
      v-if="foto"
      :src="foto"
      alt=""
      class="size-7 mt-3 shrink-0 rounded-lg object-cover"
      data-foto
    />
    <span
      v-else
      class="grid place-content-center size-7 mt-3 shrink-0 rounded-lg bg-n-blue-3 text-n-blue-11"
      aria-hidden="true"
    >
      <span class="i-lucide-sparkles size-4" />
    </span>
    <div class="flex flex-col flex-1 gap-2 min-w-0 text-n-slate-12">
      <span class="sr-only">{{
        senderName || $t('AUTONOMIA_GUIDE.TITLE')
      }}</span>
      <p
        v-if="!message?.content"
        class="mb-0 rounded-xl border border-n-weak bg-n-solid-1 px-4 py-3 text-base text-n-ruby-11"
        data-sem-texto
      >
        {{ $t('CAPTAIN.COPILOT.EMPTY_MESSAGE') }}
      </p>
      <template v-for="(pedaco, indice) in pedacos" :key="indice">
        <GuideGrafico
          v-if="pedaco.tipo === 'grafico'"
          :modo="pedaco.grafico.modo"
          :titulo="pedaco.grafico.titulo"
          :medida="pedaco.grafico.medida"
          :barras="pedaco.grafico.barras"
          :de="pedaco.grafico.de"
          :ate="pedaco.grafico.ate"
        />
        <div
          v-else
          v-dompurify-html="formatar(pedaco.texto)"
          class="rounded-xl border border-n-weak bg-n-solid-1 px-4 py-3 text-base leading-relaxed break-words text-n-slate-12 [&_p]:text-base [&_p]:leading-relaxed [&_p]:mb-2 [&_p:last-child]:mb-0 [&_ul]:my-2 [&_ul]:ps-5 [&_ul]:list-disc [&_ol]:my-2 [&_ol]:ps-5 [&_ol]:list-decimal [&>ul:last-child]:mb-0 [&>ol:last-child]:mb-0 [&_a]:text-base [&_a]:!text-n-blue-11 [&_a]:underline"
          :class="TABELA"
          data-trecho
        />
      </template>
      <!-- O que se faz com a resposta (no Copiloto: "Usar esta resposta"). -->
      <slot />
    </div>
  </div>
</template>
