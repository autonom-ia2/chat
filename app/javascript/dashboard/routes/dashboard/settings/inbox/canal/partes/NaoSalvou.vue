<script setup>
// #3669 — não deu para salvar: o que a pessoa mudou continua na tela, com "Tentar de novo" e o pedido de ajuda.
import AvisoDaJornada from '../../canais/conectar/AvisoDaJornada.vue';
import BotaoDaJornada from '../../canais/conectar/BotaoDaJornada.vue';
import PedirAjudaAEquipe from '../../canais/conectar/PedirAjudaAEquipe.vue';

defineProps({
  caixa: { type: Object, required: true },
  salvando: { type: Boolean, default: false },
  // #3766: quem sabe o que continua valendo diz isso no lugar do texto de sempre.
  texto: { type: String, default: '' },
});
defineEmits(['tentar']);
</script>

<template>
  <AvisoDaJornada
    data-nao-salvou
    tom="rubi"
    icone="i-lucide-circle-alert"
    alerta
    :titulo="$t('CANAIS_DE_ATENDIMENTO.CANAL.QUEM_ATENDE.NAO_SALVOU.TITULO')"
    :texto="
      texto || $t('CANAIS_DE_ATENDIMENTO.CANAL.QUEM_ATENDE.NAO_SALVOU.TEXTO')
    "
  >
    <template #acoes>
      <BotaoDaJornada
        data-tentar-de-novo
        icone="i-lucide-refresh-cw"
        :carregando="salvando"
        :rotulo="$t('CANAIS_DE_ATENDIMENTO.CANAL.QUEM_ATENDE.NAO_SALVOU.BOTAO')"
        @click="$emit('tentar')"
      />
      <PedirAjudaAEquipe motivo="QUEM_ATENDE" :caixa="caixa" discreto />
    </template>
  </AvisoDaJornada>
</template>
