<script setup>
// #3651 — as telas da jornada antes de o canal chegar: buscando (F5), a busca que falhou (tenta de novo) ou não achado
// (apagado, endereço antigo). Sem tela em branco: quem cai aqui sem canal tem o caminho de volta para a lista.
import MolduraDaJornada from './MolduraDaJornada.vue';
import AvisoDaJornada from './AvisoDaJornada.vue';
import BotaoDaJornada from './BotaoDaJornada.vue';

defineProps({
  passo: { type: Number, required: true },
  titulo: { type: String, required: true },
  buscando: { type: Boolean, default: false },
  falhou: { type: Boolean, default: false },
  listaDeCanais: { type: Object, required: true },
});
defineEmits(['tentar']);
</script>

<template>
  <MolduraDaJornada
    :passo="passo"
    :titulo="titulo"
    :sem-trilho="!buscando && !falhou"
  >
    <!-- O mesmo cartão branco das outras telas da jornada. -->
    <section
      class="flex flex-col gap-6 p-5 shadow-sm rounded-3xl bg-n-solid-1 ring-1 ring-inset ring-n-weak sm:p-8"
    >
      <AvisoDaJornada
        v-if="buscando"
        data-buscando-canal
        tom="azul"
        girando
        :titulo="$t('CANAIS_DE_ATENDIMENTO.CONECTAR.ABRINDO')"
      />
      <AvisoDaJornada
        v-else-if="falhou"
        data-canal-nao-abriu
        alerta
        icone="i-lucide-cloud-off"
        :titulo="$t('CANAIS_DE_ATENDIMENTO.CONECTAR.NAO_ABRIU.TITULO')"
        :texto="$t('CANAIS_DE_ATENDIMENTO.CONECTAR.NAO_ABRIU.TEXTO')"
      >
        <template #acoes>
          <BotaoDaJornada
            data-abrir-de-novo
            icone="i-lucide-refresh-cw"
            :rotulo="$t('CANAIS_DE_ATENDIMENTO.CONECTAR.NAO_ABRIU.BOTAO')"
            @click="$emit('tentar')"
          />
          <BotaoDaJornada
            secundario
            :para="listaDeCanais"
            :rotulo="$t('CANAIS_DE_ATENDIMENTO.CONECTAR.NAO_ACHOU.BOTAO')"
          />
        </template>
      </AvisoDaJornada>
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
    </section>
  </MolduraDaJornada>
</template>
