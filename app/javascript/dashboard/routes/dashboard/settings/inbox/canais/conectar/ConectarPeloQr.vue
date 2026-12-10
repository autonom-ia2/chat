<script setup>
// #3651 — Conectar, parte 2: a rota do QR Code. Acha o canal pelo endereço e entrega para a tela da conexão, que só
// existe com o canal em mãos (ela consulta a conexão dele o tempo todo).
// O diálogo de apagar mora aqui, e não na tela do QR Code: ela sai da tela assim que o canal sai da lista, antes de o
// diálogo avisar que apagou, e o aviso de um componente que já saiu se perde (a pessoa ficaria em "Não achamos este canal").
import { ref } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import ApagarCanalDialog from '../ApagarCanalDialog.vue';
import { useCanalDaJornada } from './useCanalDaJornada';
import SemCanal from './SemCanal.vue';
import TelaDoQr from './TelaDoQr.vue';

const route = useRoute();
const router = useRouter();
const { caixa, buscando, falhou, buscarCanais, listaDeCanais } =
  useCanalDaJornada();

const apagarRef = ref(null);
// Apagou o canal vazio: volta para o número, para começar de novo. Até a tela trocar, nada de "canal não achado".
const recomecando = ref(false);
const recomecar = () => {
  recomecando.value = true;
  router.replace({
    name: 'settings_inboxes_page_channel',
    params: { accountId: route.params.accountId, sub_page: 'whatsapp_api' },
  });
};
</script>

<template>
  <TelaDoQr
    v-if="caixa"
    :key="caixa.id"
    :inbox="caixa"
    @apagar="apagarRef?.abrir(caixa)"
  />
  <SemCanal
    v-else-if="!recomecando"
    :passo="1"
    :titulo="$t('CANAIS_DE_ATENDIMENTO.CONECTAR.QR.TITULO_GERAL')"
    :buscando="buscando"
    :falhou="falhou"
    :lista-de-canais="listaDeCanais"
    @tentar="buscarCanais"
  />
  <ApagarCanalDialog ref="apagarRef" @apagou="recomecar" />
</template>
