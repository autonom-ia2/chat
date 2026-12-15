<script setup>
// #3911 (S2) — a volta do Instagram de um perfil que já era canal desta conta: o servidor renova a ligação do mesmo
// canal e manda para a tela dele com `?ja_era_canal=1`. Este aviso diz o que aconteceu, em vez de a pessoa cair na tela
// do canal sem explicação. Um recado só: "Ver as conversas" já está no topo, e "Entendi" fecha o aviso.
import { useI18n } from 'vue-i18n';
import AvisoDaJornada from '../AvisoDaJornada.vue';
import BotaoDaJornada from '../BotaoDaJornada.vue';
import { perfilDoInstagram } from './metaDaJornada';

defineProps({
  caixa: { type: Object, required: true },
});
const emit = defineEmits(['entendi']);

const { t } = useI18n();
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
        data-entendi
        secundario
        :rotulo="t('CONECTAR_META.INSTAGRAM.PRONTO.ENTENDI')"
        @click="emit('entendi')"
      />
    </template>
  </AvisoDaJornada>
</template>
