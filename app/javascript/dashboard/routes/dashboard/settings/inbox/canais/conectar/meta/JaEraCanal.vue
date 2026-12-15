<script setup>
// #3911 (S2) — a volta do Instagram de um perfil que já era canal desta conta: o servidor renova a ligação do mesmo
// canal e manda para a tela dele com `?ja_era_canal=1`. Este aviso diz o que aconteceu e leva às conversas, em vez de a
// pessoa cair na tela do canal sem explicação.
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute } from 'vue-router';
import AvisoDaJornada from '../AvisoDaJornada.vue';
import BotaoDaJornada from '../BotaoDaJornada.vue';
import { perfilDoInstagram } from './metaDaJornada';

const props = defineProps({
  caixa: { type: Object, required: true },
});

const { t } = useI18n();
const route = useRoute();

const verConversas = computed(() => ({
  name: 'inbox_dashboard',
  params: { accountId: route.params.accountId, inbox_id: props.caixa.id },
}));
const outroCanal = computed(() => ({
  name: 'settings_inbox_new',
  params: { accountId: route.params.accountId },
}));
</script>

<template>
  <AvisoDaJornada
    data-ja-era-canal
    tom="verde"
    icone="i-lucide-check"
    :titulo="t('CONECTAR_META.INSTAGRAM.PRONTO.JA_ERA_TITULO')"
    :texto="
      t('CONECTAR_META.INSTAGRAM.PRONTO.JA_ERA_APOIO', {
        perfil: perfilDoInstagram(caixa),
      })
    "
  >
    <template #acoes>
      <BotaoDaJornada
        data-ver-conversas
        :para="verConversas"
        :rotulo="t('CANAIS_DE_ATENDIMENTO.CONECTAR.PRONTO.VER_CONVERSAS')"
      />
      <BotaoDaJornada
        data-outro-canal
        secundario
        icone="i-lucide-plus"
        :para="outroCanal"
        :rotulo="t('CANAIS_DE_ATENDIMENTO.CONECTAR.PRONTO.OUTRO_CANAL')"
      />
    </template>
  </AvisoDaJornada>
</template>
