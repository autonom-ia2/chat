<script setup>
import { computed, defineAsyncComponent, useTemplateRef } from 'vue';
import { useMapGetter } from 'dashboard/composables/store';
import {
  useJanelaAberta,
  useObservarJanelas,
} from 'dashboard/composables/useJanelaAberta';
import { useCallsStore } from 'dashboard/stores/calls';
import { useLigacoesWahaStore } from 'dashboard/stores/ligacoesWaha';
import { useTecladoDaLigacao } from './useTecladoDaLigacao';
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

const { naFrente, gavetaAberta } = useJanelaAberta();
const raiz = useTemplateRef('raiz');
useTecladoDaLigacao(raiz, gavetaAberta);
useObservarJanelas(
  computed(() => naFlutuante.value || ligacoesWaha.ligacoes.length > 0)
);
</script>

<template>
  <Teleport :to="naFrente || 'body'" :disabled="!naFrente">
    <div
      ref="raiz"
      data-ligacao-na-frente
      :dir="isRTL ? 'rtl' : 'ltr'"
      class="fixed z-[10002] text-base text-start text-n-slate-12"
    >
      <FloatingCallWidget v-if="naFlutuante" />
      <JanelaDaLigacaoWaha />
    </div>
  </Teleport>
</template>
