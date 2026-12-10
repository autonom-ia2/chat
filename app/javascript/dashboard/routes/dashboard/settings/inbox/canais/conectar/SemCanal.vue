<script setup>
// #3651 — as telas da jornada antes de o canal chegar: buscando (F5) ou não achado (apagado, endereço antigo). Sem tela
// em branco: quem cai aqui sem canal tem o caminho de volta para a lista.
import MolduraDaJornada from './MolduraDaJornada.vue';
import AvisoDaJornada from './AvisoDaJornada.vue';
import BotaoDaJornada from './BotaoDaJornada.vue';

defineProps({
  passo: { type: Number, required: true },
  titulo: { type: String, required: true },
  buscando: { type: Boolean, default: false },
  listaDeCanais: { type: Object, required: true },
});
</script>

<template>
  <MolduraDaJornada :passo="passo" :titulo="titulo">
    <AvisoDaJornada
      v-if="buscando"
      data-buscando-canal
      tom="azul"
      girando
      :titulo="$t('CANAIS_DE_ATENDIMENTO.CONECTAR.ABRINDO')"
    />
    <AvisoDaJornada
      v-else
      data-canal-nao-achado
      alerta
      :titulo="$t('CANAIS_DE_ATENDIMENTO.CONECTAR.NAO_ACHOU.TITULO')"
      :texto="$t('CANAIS_DE_ATENDIMENTO.CONECTAR.NAO_ACHOU.TEXTO')"
    >
      <template #acoes>
        <BotaoDaJornada
          :para="listaDeCanais"
          :rotulo="$t('CANAIS_DE_ATENDIMENTO.CONECTAR.NAO_ACHOU.BOTAO')"
        />
      </template>
    </AvisoDaJornada>
  </MolduraDaJornada>
</template>
