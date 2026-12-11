<script setup>
// #3651 PR 2 — Conectar de outro jeito: com os dados da Meta. O passo a passo de sempre (`WhatsappManualSetup`, com os
// vídeos e a configuração do retorno por dentro) dentro da moldura da jornada. Os nomes dos campos são os da tela da
// Meta, porque é de lá que a pessoa copia (a exceção ao "sem termo técnico", aprovada no esboço). No fim, Quem atende.
import { computed, provide } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute } from 'vue-router';
import WhatsappManualSetup from '../../channels/WhatsappManualSetup.vue';
import MolduraDaJornada from './MolduraDaJornada.vue';
import AvisoDaJornada from './AvisoDaJornada.vue';
import { ROTAS, rotaDoPasso } from './jornada';

const props = defineProps({
  // Com o Facebook disponível, o "voltar" leva a ele; sem ele, esta é a tela principal e volta à escolha do canal.
  comFacebook: { type: Boolean, default: false },
  // A Meta suspendeu a criação pelo Facebook: este caminho só serve para número que já usa a conexão oficial.
  foraDoAr: { type: Boolean, default: false },
});

const { t } = useI18n();
const route = useRoute();
provide('destinoDoCanalCriado', id =>
  rotaDoPasso({ ...route, query: {} }, ROTAS.QUEM, Number(id))
);

const voltar = computed(() =>
  props.comFacebook
    ? {
        para: {
          name: route.name,
          params: route.params,
          query: {},
        },
        rotulo: t('CANAIS_DE_ATENDIMENTO.CONECTAR.OFICIAL.VOLTAR_AO_FACEBOOK'),
      }
    : null
);
// O "voltar" do primeiro passo do roteiro vai para o mesmo lugar que o da moldura.
provide(
  'voltarDaJornada',
  computed(
    () =>
      voltar.value?.para || {
        name: 'settings_inbox_new',
        params: { accountId: route.params.accountId },
      }
  )
);
</script>

<template>
  <MolduraDaJornada
    :passo="1"
    oficial
    :titulo="$t('CANAIS_DE_ATENDIMENTO.CONECTAR.OFICIAL.META.TITULO')"
    :voltar="voltar"
    :volta-para-a-escolha="!comFacebook"
  >
    <template #apoio>
      <p>{{ $t('CANAIS_DE_ATENDIMENTO.CONECTAR.OFICIAL.META.APOIO') }}</p>
    </template>

    <AvisoDaJornada
      v-if="foraDoAr"
      data-meta-fora-do-ar
      :titulo="
        $t('CANAIS_DE_ATENDIMENTO.CONECTAR.OFICIAL.META.FORA_DO_AR.TITULO')
      "
      :texto="
        $t('CANAIS_DE_ATENDIMENTO.CONECTAR.OFICIAL.META.FORA_DO_AR.TEXTO')
      "
    />
    <WhatsappManualSetup sem-cabecalho />
  </MolduraDaJornada>
</template>
