<script setup>
import { computed, defineAsyncComponent, useTemplateRef, watch } from 'vue';
import { useElementSize, useWindowSize } from '@vueuse/core';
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
const cartaoAlto = computed(() =>
  ligacoesWaha.ligacoes.some(({ estado }) => AINDA_TOCANDO.includes(estado))
);
// As alturas de verdade: com elas, cada cartão sobe ou desce só o que falta para os dois caberem (#4086).
const waha = useTemplateRef('waha');
const { height: alturaDaWaha } = useElementSize(waha);
// Na conversa aberta, o cartão sai depois que a agente de IA atende: sem ele aqui, o outro fica como se estivesse só.
const duasSoltas = computed(() => naFlutuante.value && alturaDaWaha.value > 0);
const VAO = 12;
const alturas = computed(() => {
  const outra = naFlutuante.value ? Math.ceil(alturaDaOutra.value) : 0;
  const doQrCode = Math.ceil(alturaDaWaha.value);
  return {
    '--outra-ligacao': outra ? `${outra + VAO}px` : '0px',
    '--cartao-waha': `${doQrCode}px`,
    // Com três ligações nem assim cabe: a pilha cobre no máximo a linha de estado do outro, nunca os botões dele.
    '--piso': outra
      ? `calc(${outra + VAO}px - 2rem + var(--guia-embaixo, 0px))`
      : '0.5rem',
    '--as-duas': outra && doQrCode ? `${outra + doQrCode + 2 * VAO}px` : '0px',
  };
});
// Com o teclado numérico aberto num notebook ou num celular em pé, só cabe o outro: em ligação, este vira a barra fina.
const COM_TECLADO = 300;
const { height: alturaDaTela } = useWindowSize();
const apertada = computed(
  () =>
    naFlutuante.value &&
    alturaDaOutra.value > COM_TECLADO &&
    alturaDaTela.value > 496 &&
    alturaDaTela.value <= 848
);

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
    <!-- Celular deitado com o Guia ao lado: na metade que sobra, os dois cartões não cabem, e "Encerrar" saía da borda.
         Enquanto há duas ligações, eles passam por cima do Guia (#4086). -->
    <div
      ref="raiz"
      data-ligacao-na-frente
      :dir="isRTL ? 'rtl' : 'ltr'"
      :data-duas="duasSoltas ? '' : undefined"
      :data-tocando-junto="naFlutuante && cartaoAlto ? '' : undefined"
      class="group/ligacao fixed z-[10002] text-base text-start text-n-slate-12 [@media(max-height:31rem)]:data-[duas]:[--guia-ao-lado:0px]"
      :style="alturas"
    >
      <FloatingCallWidget v-if="naFlutuante" ref="flutuante" />
      <JanelaDaLigacaoWaha
        ref="waha"
        :apertada="apertada"
        :com-outra="naFlutuante"
      />
    </div>
  </Teleport>
</template>
