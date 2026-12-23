<script setup>
import { computed, nextTick, provide, ref, watch } from 'vue';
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

// #4084 — o lugar do Guia na tela: ao lado da página no computador, embaixo dela
// no celular. Quando uma janela nativa abre, ela trava tudo o que está fora; o
// Guia entra nela para a pessoa continuar lendo (e perguntando) enquanto preenche.
const isRTL = useMapGetter('accounts/isRTL');
const { aberto } = usePainelDoGuia();
const { passos } = usePassosDoGuia();
const { janela } = useJanelaAberta();
provide(JANELA_DO_GUIA, true);
useObservarJanelas(computed(() => aberto.value || Boolean(passos.value)));

// Mudar de lugar no documento zera a rolagem: a conversa volta para onde estava.
const raiz = ref(null);
watch(janela, async () => {
  const roladas = [...(raiz.value?.querySelectorAll('*') || [])]
    .filter(el => el.scrollTop > 0)
    .map(el => [el, el.scrollTop]);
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
  <Teleport :to="janela || 'body'" :disabled="!janela">
    <div
      ref="raiz"
      data-guia-na-tela
      :dir="isRTL ? 'rtl' : 'ltr'"
      :class="
        janela
          ? 'fixed z-50 end-0 bottom-0 max-md:start-0 md:top-0 text-base text-start text-n-slate-12'
          : 'contents'
      "
    >
      <AutonomiaGuideContainer />
      <GuiaPassos />
    </div>
  </Teleport>
  <GuideHighlight />
</template>
