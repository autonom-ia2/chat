<script setup>
import { computed, defineAsyncComponent, useTemplateRef, watch } from 'vue';
import { useElementSize } from '@vueuse/core';
import { useMapGetter } from 'dashboard/composables/store';
import {
  useJanelaAberta,
  useObservarJanelas,
} from 'dashboard/composables/useJanelaAberta';
import { useCallsStore } from 'dashboard/stores/calls';
import { useLigacoesWahaStore } from 'dashboard/stores/ligacoesWaha';
import { useTecladoDaLigacao } from './useTecladoDaLigacao';
import { baixarTeclado, estaEscrevendo } from './estaEscrevendo';
import { AINDA_TOCANDO, ESTADOS } from './waha/estados';
import JanelaDaLigacaoWaha from './waha/JanelaDaLigacaoWaha.vue';

const FloatingCallWidget = defineAsyncComponent(
  () => import('./FloatingCallWidget.vue')
);

// #4168 — a ligação fica à frente de tudo o que estiver aberto: quem está numa gaveta ou janela precisa achar
// "Atender" e "Encerrar". Uma camada só, acima das gavetas, das janelas antigas (`z-[9990]`) e dos documentos em
// tela cheia (`z-[10000]`). A janela nativa trava o que está fora dela: o cartão entra nela, como o Guia (#4084).
const isRTL = useMapGetter('accounts/isRTL');
const chamadas = useCallsStore();
const ligacoesWaha = useLigacoesWahaStore();
const naFlutuante = computed(
  () => chamadas.hasActiveCall || chamadas.hasIncomingCall
);

// Uma ligação de cada tipo ao mesmo tempo: o cartão do QR Code dá lugar ao outro, e os botões dos dois ficam à vista.
const flutuante = useTemplateRef('flutuante');
const { height: alturaDaOutra } = useElementSize(flutuante);
// Enquanto não atendem, o cartão do QR Code é alto: ele sobe só até onde "Atender" cabe.
const cartaoAlto = computed(() =>
  ligacoesWaha.ligacoes.some(({ estado }) => AINDA_TOCANDO.includes(estado))
);
const espacoDaOutra = computed(() => {
  if (!naFlutuante.value || !alturaDaOutra.value) return '0px';
  const altura = `${Math.ceil(alturaDaOutra.value) + 12}px`;
  return cartaoAlto.value
    ? `clamp(0px, ${altura}, calc(100dvh - 29.5rem))`
    : altura;
});

const { naFrente, algoNaFrente, gavetaAberta } = useJanelaAberta();
const raiz = useTemplateRef('raiz');
useTecladoDaLigacao(raiz, gavetaAberta);
useObservarJanelas(
  computed(() => naFlutuante.value || ligacoesWaha.ligacoes.length > 0)
);

// No celular, o teclado cobre a página e esconderia "Atender": quando começa a tocar, ele desce e o texto fica no campo
// (#4168). Depois dos cartões, que olham quem está escrevendo para não levar o foco.
const tocandoWaha = computed(() =>
  ligacoesWaha.ligacoes.some(({ estado }) => estado === ESTADOS.TOCANDO)
);
const tocando = computed(() => chamadas.hasIncomingCall || tocandoWaha.value);
watch(
  tocando,
  sim => {
    const deToque = window.matchMedia?.('(pointer: coarse)').matches;
    if (!sim || !deToque || !estaEscrevendo()) return;
    if (algoNaFrente.value) baixarTeclado();
    // Sem nada aberto, o cartão do QR Code já tirava o foco do campo.
    else if (tocandoWaha.value) document.activeElement.blur();
  },
  { flush: 'post' }
);
</script>

<template>
  <Teleport :to="naFrente || 'body'" :disabled="!naFrente">
    <div
      ref="raiz"
      data-ligacao-na-frente
      :dir="isRTL ? 'rtl' : 'ltr'"
      :data-duas="
        naFlutuante && ligacoesWaha.ligacoes.length > 0 ? '' : undefined
      "
      :data-tocando-junto="naFlutuante && cartaoAlto ? '' : undefined"
      class="group/ligacao fixed z-[10002] text-base text-start text-n-slate-12"
      :style="{ '--outra-ligacao': espacoDaOutra }"
    >
      <FloatingCallWidget v-if="naFlutuante" ref="flutuante" />
      <JanelaDaLigacaoWaha />
    </div>
  </Teleport>
</template>
