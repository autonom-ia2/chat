<script setup>
// #3669 — o cartão não abriu: diz o que houve, que tentamos de novo sozinhos e dá as saídas (carregar agora e pedir ajuda).
import AvisoDaJornada from '../../canais/conectar/AvisoDaJornada.vue';
import BotaoDaJornada from '../../canais/conectar/BotaoDaJornada.vue';
import PedirAjudaAEquipe from '../../canais/conectar/PedirAjudaAEquipe.vue';

defineProps({
  titulo: { type: String, required: true },
  caixa: { type: Object, required: true },
  motivo: { type: String, required: true },
  // A falha não muda sozinha (sem acesso, por exemplo): sem a promessa de tentar de novo.
  parada: { type: Boolean, default: false },
});
defineEmits(['carregar']);
</script>

<template>
  <AvisoDaJornada
    data-nao-carregou
    alerta
    :titulo="titulo"
    :texto="
      parada
        ? $t('CANAIS_DE_ATENDIMENTO.CANAL.QUEM_ATENDE.NAO_CARREGOU.PARADA')
        : $t('CANAIS_DE_ATENDIMENTO.CANAL.QUEM_ATENDE.NAO_CARREGOU.TEXTO')
    "
  >
    <template #acoes>
      <BotaoDaJornada
        data-carregar-agora
        icone="i-lucide-refresh-cw"
        :rotulo="
          $t('CANAIS_DE_ATENDIMENTO.CANAL.QUEM_ATENDE.NAO_CARREGOU.BOTAO')
        "
        @click="$emit('carregar')"
      />
      <PedirAjudaAEquipe :motivo="motivo" :caixa="caixa" discreto />
    </template>
  </AvisoDaJornada>
</template>
