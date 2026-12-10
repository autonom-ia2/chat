<script setup>
// #3651 — Conectar, parte 2: a rota do QR Code. Acha o canal pelo endereço e entrega para a tela da conexão, que só
// existe com o canal em mãos (ela consulta a conexão dele o tempo todo).
import { useCanalDaJornada } from './useCanalDaJornada';
import SemCanal from './SemCanal.vue';
import TelaDoQr from './TelaDoQr.vue';

const { caixa, buscando, listaDeCanais } = useCanalDaJornada();
</script>

<template>
  <TelaDoQr v-if="caixa" :key="caixa.id" :inbox="caixa" />
  <SemCanal
    v-else
    :passo="1"
    :titulo="$t('CANAIS_DE_ATENDIMENTO.CONECTAR.QR.TITULO_GERAL')"
    :buscando="buscando"
    :lista-de-canais="listaDeCanais"
  />
</template>
