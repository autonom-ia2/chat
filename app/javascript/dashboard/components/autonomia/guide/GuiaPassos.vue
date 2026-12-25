<script setup>
import { computed, nextTick, ref, watch } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import { useElementSize, useResizeObserver, useWindowSize } from '@vueuse/core';
import MessageFormatter from 'shared/helpers/MessageFormatter.js';
import wootConstants from 'dashboard/constants/globals';
import { useMapGetter } from 'dashboard/composables/store';
import { contextoAtual } from 'dashboard/composables/useContextoDaTela';
import { useDigitando } from 'dashboard/composables/useDigitando';
import { useReservarEspaco } from 'dashboard/composables/useEspacoDoGuia';
import { useJanelaAberta } from 'dashboard/composables/useJanelaAberta';
import { usePainelDoGuia } from 'dashboard/composables/usePainelDoGuia';
import { usePassosDoGuia } from 'dashboard/composables/usePassosDoGuia';
import { useGuideHighlight } from 'dashboard/store/modules/guideHighlight';
import Button from 'dashboard/components-next/button/Button.vue';
import GuideDot from './GuideDot.vue';
import GuideGrafico from './GuideGrafico.vue';
import { pedacosDaResposta } from './graficosNaResposta';
import { useTelaTemGuia } from './telaComGuia';
import { useAvisosDoGuia } from './useAvisosDoGuia';
import { SITUACOES, useVozDoGuia } from './voz/useVozDoGuia';

// #4084 — no celular, o passo a passo a um toque enquanto a pessoa faz: uma barra
// no pé que abre a resposta do Guia. Ela não cobre nada: a tela, o formulário e o
// menu terminam em cima dela (useEspacoDoGuia).
const route = useRoute();
const router = useRouter();
const { width: larguraDaTela } = useWindowSize();
const accountId = useMapGetter('getCurrentAccountId');
const { aberto: painelAberto, abrir: abrirGuia } = usePainelDoGuia();
const {
  passos,
  abertos,
  proximo,
  indo,
  tirar,
  indoVer,
  abriuCard,
  naoAbriu,
  mudouDeTela,
  chegou,
} = usePassosDoGuia();
const { quantidade: avisosNovos } = useAvisosDoGuia();
const { temJanela, noMeio } = useJanelaAberta();
const destaque = useGuideHighlight();
const digitando = useDigitando();
const telaTemGuia = useTelaTemGuia();
const { estado: voz } = useVozDoGuia();

const noCelular = computed(
  () => larguraDaTela.value < wootConstants.SMALL_SCREEN_BREAKPOINT
);
const visivel = computed(
  () =>
    Boolean(passos.value) &&
    noCelular.value &&
    !painelAberto.value &&
    !telaTemGuia.value &&
    !digitando.value &&
    // #4086: conversando por voz, a barra dela ocupa este lugar.
    voz.situacao === SITUACOES.DESLIGADA
);

// #4083 — falta conferir outro cliente: a barra é o botão dele, até com um card aberto. Com um formulário no meio da
// tela, não: a pessoa sairia dele sem querer.
const proximoNaBarra = computed(() => (noMeio.value ? null : proximo.value));
const irVer = async ({ chave, alvo }) => {
  indoVer(chave);
  await router.push(alvo);
  chegou(router.currentRoute.value.path);
};
// O quadro diz ao Guia qual card está aberto (#934). Quando ele tira o card do endereço, a troca não aconteceu.
const cardAberto = computed(
  () =>
    contextoAtual(route).aberto?.find(({ recurso }) => recurso === 'crm/cards')
      ?.id
);
watch(
  [cardAberto, indo, passos],
  ([id], [antes]) => id && abriuCard(id, id !== antes)
);
watch(
  () => route.query.card_id,
  id => !id && naoAbriu()
);

const formatar = texto => new MessageFormatter(texto).formattedMessage;
const pedacos = computed(() =>
  pedacosDaResposta(passos.value?.texto, passos.value?.graficos).map(pedaco =>
    pedaco.tipo === 'texto'
      ? { ...pedaco, html: formatar(pedaco.texto) }
      : pedaco
  )
);
const emPassos = computed(() =>
  pedacos.value.some(pedaco => pedaco.html?.includes('<ol'))
);

const raiz = ref(null);
const { height: altura } = useElementSize(raiz, undefined, {
  box: 'border-box',
});
useReservarEspaco(
  'embaixo',
  computed(() => (visivel.value ? altura.value : 0))
);

// Lista mais alta que o espaço: a seta diz que tem mais passo embaixo.
const SOBRA_PX = 8;
const lista = ref(null);
const temMais = ref(false);
const conferirFim = () => {
  const el = lista.value;
  temMais.value =
    Boolean(el) && el.scrollHeight - el.scrollTop - el.clientHeight > SOBRA_PX;
};
const verMais = () => {
  const el = lista.value;
  el.scrollBy({ top: el.clientHeight - 48, behavior: 'smooth' });
};
useResizeObserver(lista, conferirFim);
watch([pedacos, abertos], conferirFim, { flush: 'post' });

// A lista sai da tela enquanto a pessoa digita ou esconde os passos, e volta no
// passo em que ela estava, também quando ela vai a outro lugar da mesma resposta.
// Resposta nova começa do primeiro.
let ondeLia = 0;
const aoRolar = () => {
  if (!lista.value) return;
  ondeLia = lista.value.scrollTop;
  conferirFim();
};
watch(
  () => passos.value?.texto,
  () => {
    ondeLia = 0;
  }
);
watch(
  lista,
  el => {
    if (el) el.scrollTop = ondeLia;
  },
  { flush: 'post' }
);

watch(() => route.path, mudouDeTela);
watch(accountId, tirar);

const botaoVer = ref(null);
const botaoEsconder = ref(null);
const focar = async botao => {
  await nextTick();
  botao.value?.focus({ preventScroll: true });
};

// Abriu os passos: a tela encolheu e o botão indicado pode ter ficado para baixo.
// O "é aqui" acende de novo e traz ele de volta à vista. Com um formulário aberto,
// a pessoa já passou dele.
const abrir = () => {
  abertos.value = true;
  focar(botaoEsconder);
  if (passos.value.destaque && !temJanela.value) {
    destaque.show(passos.value.destaque);
  }
};
const esconder = () => {
  abertos.value = false;
  focar(botaoVer);
};
// O painel do Guia saiu da frente: o foco vem para cá, onde a bolinha estaria.
watch(painelAberto, aberto => {
  if (!aberto && visivel.value) focar(abertos.value ? botaoEsconder : botaoVer);
});
</script>

<template>
  <section
    v-if="visivel"
    ref="raiz"
    data-guia-passos
    :aria-label="
      emPassos
        ? $t('AUTONOMIA_GUIDE.PASSOS.TITULO')
        : $t('AUTONOMIA_GUIDE.PASSOS.TITULO_RESPOSTA')
    "
    class="flex flex-col w-full shrink-0 border-t border-n-weak bg-n-solid-1 text-n-slate-12 shadow-[0_-4px_16px_rgba(0,0,0,0.06)]"
  >
    <div v-if="!abertos" class="flex items-stretch h-14">
      <div
        v-if="proximoNaBarra"
        class="flex flex-1 items-center min-w-0 ps-4 pe-3"
      >
        <Button
          data-ver-proximo
          :label="proximoNaBarra.rotulo"
          icon="i-lucide-arrow-right"
          trailing-icon
          blue
          faded
          class="max-w-full min-h-11 [&>span]:truncate"
          @click="irVer(proximoNaBarra)"
        />
      </div>
      <button
        ref="botaoVer"
        type="button"
        aria-expanded="false"
        data-ver-passos
        class="flex items-center min-w-0 text-base font-semibold text-n-blue-11 focus-visible:outline focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-n-blue-11"
        :class="
          proximoNaBarra
            ? 'relative justify-center w-12 shrink-0'
            : 'flex-1 gap-2 px-4'
        "
        @click="abrir"
      >
        <span class="relative grid shrink-0" aria-hidden="true">
          <span
            class="size-5"
            :class="
              emPassos
                ? 'i-lucide-list-ordered'
                : 'i-lucide-message-square-text'
            "
          />
          <GuideDot
            v-if="avisosNovos > 0"
            class="scale-75 -translate-y-1 ltr:translate-x-1 rtl:-translate-x-1"
          />
        </span>
        <span :class="proximoNaBarra ? 'sr-only' : 'truncate'">
          {{
            emPassos
              ? $t('AUTONOMIA_GUIDE.PASSOS.VER')
              : $t('AUTONOMIA_GUIDE.PASSOS.VER_RESPOSTA')
          }}
        </span>
        <span v-if="avisosNovos > 0" class="sr-only">
          {{
            $t(
              'AUTONOMIA_GUIDE.AVISOS.LAUNCHER_LABEL',
              { count: avisosNovos },
              avisosNovos
            )
          }}
        </span>
        <span
          v-if="!proximoNaBarra"
          class="i-lucide-chevron-up size-5 shrink-0 ms-auto"
          aria-hidden="true"
        />
      </button>
      <!-- Com um formulário aberto, o X some: sem ele a pessoa não perde a ajuda
           no meio, nem acha que o X fecha o formulário. -->
      <button
        v-if="!temJanela"
        type="button"
        data-tirar-passos
        :aria-label="$t('AUTONOMIA_GUIDE.PASSOS.TIRAR')"
        class="flex items-center justify-end w-12 pe-4 shrink-0 text-n-slate-11 focus-visible:outline focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-n-blue-11"
        @click="tirar"
      >
        <span class="i-lucide-x size-5" aria-hidden="true" />
      </button>
    </div>

    <!-- No celular deitado, "Perguntar ao Guia" sobe para a linha do título: embaixo, não sobrava lugar para nenhum
         passo (#4084). -->
    <div
      v-else
      class="flex flex-col [@media(max-height:26rem)_and_(min-width:30rem)]:grid [@media(max-height:26rem)_and_(min-width:30rem)]:grid-cols-[1fr_auto] [@media(max-height:26rem)_and_(min-width:30rem)]:grid-rows-[auto_minmax(0,1fr)]"
      :class="passos.aConferir.length ? 'max-h-[60dvh]' : 'max-h-[40dvh]'"
    >
      <header
        class="flex items-center justify-between shrink-0 h-[3.25rem] ps-4 border-b border-n-weak"
      >
        <h2 class="mb-0 text-base font-semibold text-n-slate-12">
          {{
            emPassos
              ? $t('AUTONOMIA_GUIDE.PASSOS.TITULO')
              : $t('AUTONOMIA_GUIDE.PASSOS.TITULO_RESPOSTA')
          }}
        </h2>
        <button
          ref="botaoEsconder"
          type="button"
          aria-expanded="true"
          data-esconder-passos
          class="h-11 px-4 text-base font-semibold text-n-blue-11 focus-visible:outline focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-n-blue-11"
          @click="esconder"
        >
          {{ $t('AUTONOMIA_GUIDE.PASSOS.ESCONDER') }}
        </button>
      </header>
      <div
        class="relative flex flex-col min-h-0 [@media(max-height:26rem)_and_(min-width:30rem)]:row-start-2 [@media(max-height:26rem)_and_(min-width:30rem)]:col-span-2"
      >
        <div
          ref="lista"
          class="flex flex-col gap-3 p-4 overflow-y-auto min-h-0"
          @scroll.passive="aoRolar"
        >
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
              v-dompurify-html="pedaco.html"
              class="text-base leading-6 break-words [&_p]:text-base [&_p]:leading-6 [&_p]:mb-3 [&_p:last-child]:mb-0 [&_ul]:my-3 [&_ul]:ps-5 [&_ul]:list-disc [&_ol]:my-3 [&_ol:first-child]:mt-0 [&_ol:last-child]:mb-0 [&_ol]:ps-5 [&_ol]:list-decimal [&_li]:mb-3 [&_li:last-child]:mb-0 [&_ol>li]:marker:font-semibold [&_ol>li]:marker:text-n-blue-12 [&_a]:text-n-blue-11 [&_a]:underline"
            />
          </template>
          <div
            v-if="passos.aConferir.length"
            class="flex flex-col items-start gap-3"
          >
            <Button
              v-for="tela in passos.aConferir"
              :key="tela.chave"
              data-a-conferir
              :label="tela.rotulo"
              icon="i-lucide-arrow-right"
              trailing-icon
              blue
              faded
              class="max-w-full min-h-11 [&>span]:truncate"
              @click="irVer(tela)"
            />
          </div>
        </div>
        <!-- Só para a vista e o toque: pelo teclado e pelo leitor de tela a lista
             já rola sozinha. -->
        <button
          v-if="temMais"
          type="button"
          tabindex="-1"
          aria-hidden="true"
          data-tem-mais
          class="absolute inset-x-0 bottom-0 flex items-end justify-center h-11 pb-0.5 bg-gradient-to-t from-n-solid-1 from-40% to-transparent text-n-slate-11"
          @click="verMais"
        >
          <span class="i-lucide-chevrons-down size-6 opacity-70" />
        </button>
      </div>
      <div
        class="shrink-0 border-t border-n-weak [@media(max-height:26rem)_and_(min-width:30rem)]:row-start-1 [@media(max-height:26rem)_and_(min-width:30rem)]:col-start-2 [@media(max-height:26rem)_and_(min-width:30rem)]:border-t-0 [@media(max-height:26rem)_and_(min-width:30rem)]:border-b"
      >
        <button
          type="button"
          data-perguntar-ao-guia
          :aria-label="
            avisosNovos > 0
              ? $t(
                  'AUTONOMIA_GUIDE.AVISOS.LAUNCHER_LABEL',
                  { count: avisosNovos },
                  avisosNovos
                )
              : undefined
          "
          class="flex items-center justify-center gap-2 w-full h-12 [@media(max-height:26rem)_and_(min-width:30rem)]:h-[calc(3.25rem-1px)] [@media(max-height:26rem)_and_(min-width:30rem)]:px-4 text-base font-semibold text-n-blue-11 focus-visible:outline focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-n-blue-11"
          @click="abrirGuia()"
        >
          {{ $t('AUTONOMIA_GUIDE.PASSOS.PERGUNTAR') }}
          <GuideDot
            v-if="avisosNovos > 0"
            :numero="avisosNovos"
            class="!relative !inset-auto shrink-0"
          />
        </button>
      </div>
    </div>
  </section>
  <template v-else />
</template>
