<script setup>
import { useMapGetter } from 'dashboard/composables/store';
import { espacoDoGuia } from 'dashboard/composables/useEspacoDoGuia';
import { useJanelaAberta } from 'dashboard/composables/useJanelaAberta';
import BarraDaVoz from './BarraDaVoz.vue';
import { alturaDoTeclado } from './useVistaDoCelular';

// O lugar da barra (#4086): o pé da tela, em toda a largura. Uma janela nativa trava o que está fora dela; a barra entra
// na janela para a pessoa continuar a conversa, e o lugar dela na página fica guardado (no celular, quem guarda é o
// GuiaNaTela).
const isRTL = useMapGetter('accounts/isRTL');
const { janela } = useJanelaAberta();
</script>

<template>
  <div
    v-if="janela && espacoDoGuia.embaixo"
    class="shrink-0 max-md:hidden"
    :style="{ height: `${espacoDoGuia.embaixo}px` }"
  />
  <Teleport :to="janela || 'body'" :disabled="!janela">
    <div
      data-guia-na-tela
      data-voz-na-tela
      :dir="isRTL ? 'rtl' : 'ltr'"
      :class="
        janela ? 'fixed z-[60] inset-x-0 text-base text-start' : 'contents'
      "
      :style="janela ? { bottom: `${alturaDoTeclado}px` } : undefined"
    >
      <BarraDaVoz />
    </div>
  </Teleport>
</template>
