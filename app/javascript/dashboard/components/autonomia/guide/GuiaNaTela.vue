<script setup>
import { computed, nextTick, provide, ref, watch } from 'vue';
import { useEventListener } from '@vueuse/core';
import { useMapGetter } from 'dashboard/composables/store';
import { espacoDoGuia } from 'dashboard/composables/useEspacoDoGuia';
import {
  JANELA_DO_GUIA,
  useJanelaAberta,
  useObservarJanelas,
} from 'dashboard/composables/useJanelaAberta';
import { usePainelDoGuia } from 'dashboard/composables/usePainelDoGuia';
import { usePassosDoGuia } from 'dashboard/composables/usePassosDoGuia';
import AutonomiaGuideContainer from './AutonomiaGuideContainer.vue';
import GuiaPassos from './GuiaPassos.vue';
import GuideHighlight from './GuideHighlight.vue';
import { SITUACOES, useVozDoGuia } from './voz/useVozDoGuia';

// #4084 — o lugar do Guia na tela: ao lado da página no computador, embaixo dela
// no celular. Quando uma janela nativa abre, ela trava tudo o que está fora; o
// Guia entra nela para a pessoa continuar lendo (e perguntando) enquanto preenche.
const isRTL = useMapGetter('accounts/isRTL');
const { aberto } = usePainelDoGuia();
const { passos } = usePassosDoGuia();
const { janela } = useJanelaAberta();
provide(JANELA_DO_GUIA, true);
// #4086: a barra da voz também entra na janela, com esta mesma leitura.
const { estado: voz } = useVozDoGuia();
useObservarJanelas(
  computed(
    () =>
      aberto.value ||
      Boolean(passos.value) ||
      voz.situacao !== SITUACOES.DESLIGADA
  )
);

// Mudar de lugar no documento zera a rolagem: a conversa volta para onde estava. A
// posição é anotada enquanto a pessoa rola, porque dentro de uma janela que acabou
// de fechar toda rolagem já lê zero.
const raiz = ref(null);
const rolagens = new WeakMap();
useEventListener(
  raiz,
  'scroll',
  ({ target }) => {
    if (target.getClientRects().length) rolagens.set(target, target.scrollTop);
  },
  { capture: true, passive: true }
);
watch(janela, async () => {
  const roladas = [...(raiz.value?.querySelectorAll('*') || [])]
    .map(el => [el, el.scrollTop || rolagens.get(el)])
    .filter(([, topo]) => topo > 0);
  await nextTick();
  roladas.forEach(([el, topo]) => {
    el.scrollTop = topo;
  });
});

// O lugar que o Guia deixou na página fica guardado, para ela não se mexer atrás
// da janela.
const lugarGuardado = computed(() => ({
  width: espacoDoGuia.aoLado ? `${espacoDoGuia.aoLado}px` : undefined,
  height: espacoDoGuia.embaixo ? `${espacoDoGuia.embaixo}px` : undefined,
}));
</script>

<template>
  <div v-if="janela" class="shrink-0" :style="lugarGuardado" />
  <!-- `cancel`: desistir de escolher um arquivo no Guia chegaria à janela em volta como um pedido para fechar. -->
  <Teleport :to="janela || 'body'" :disabled="!janela">
    <div
      ref="raiz"
      data-guia-na-tela
      :dir="isRTL ? 'rtl' : 'ltr'"
      :class="
        janela
          ? 'fixed z-50 end-0 bottom-0 max-md:start-0 md:top-0 md:bottom-[var(--guia-embaixo,0px)] text-base text-start text-n-slate-12'
          : 'contents'
      "
      @cancel.stop
    >
      <AutonomiaGuideContainer />
      <GuiaPassos />
    </div>
  </Teleport>
  <GuideHighlight />
</template>
