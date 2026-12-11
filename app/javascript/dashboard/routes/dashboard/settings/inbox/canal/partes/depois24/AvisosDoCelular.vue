<script setup>
// #3669 (telas 43 a 45) — o que o WhatsApp avisou sobre este número e o mesmo número ligado em outro canal. Só avisam:
// nada aqui pede ação, a não ser apagar o canal que sobrou.
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import { fusoDaConta } from 'dashboard/helper/fusoDaConta';
import AvisoDaJornada from '../../../canais/conectar/AvisoDaJornada.vue';
import BotaoDaJornada from '../../../canais/conectar/BotaoDaJornada.vue';
import {
  timelockEndFor,
  limitDate,
  limitDateTime,
} from '../../../settingsPage/whatsappHybridState';

const props = defineProps({
  estado: { type: Object, required: true },
  agora: { type: Number, required: true },
  contaId: { type: [Number, String], required: true },
});

const { t, locale } = useI18n();
const { currentAccount } = useAccount();
const opcoesDeData = computed(() => ({
  locale: locale.value,
  timeZone: fusoDaConta(currentAccount.value),
  longo: true,
}));

const statusDoCiclo = computed(() => props.estado.capping?.status || 'NONE');
const perto = computed(() =>
  ['FIRST_WARNING', 'SECOND_WARNING'].includes(statusDoCiclo.value)
);

// Bloqueio do ciclo (até o fim do ciclo) ou limite temporário (até a hora informada). Os dois dizem a mesma coisa à pessoa.
const limite = computed(() => {
  if (statusDoCiclo.value === 'CAPPED') {
    const fim = props.estado.capping?.cycle_end;
    return { data: fim ? limitDate(fim, opcoesDeData.value) : '' };
  }
  const fim = timelockEndFor(props.estado, props.agora);
  if (!fim) return null;
  if (fim === true) return { data: '' };
  return {
    data: limitDateTime(props.estado.timelock.ends_at, opcoesDeData.value),
  };
});

const outrosCanais = computed(() =>
  (props.estado.same_number_inboxes || []).join(', ')
);
</script>

<template>
  <AvisoDaJornada
    v-if="limite"
    data-aviso-limite
    tom="ambar"
    icone="i-lucide-hourglass"
    :titulo="
      limite.data
        ? t('CANAL_24H.AVISO.LIMITE_TITULO', { data: limite.data })
        : t('CANAL_24H.AVISO.LIMITE_TITULO_SEM_DATA')
    "
    :texto="t('CANAL_24H.AVISO.LIMITE_TEXTO')"
  />
  <AvisoDaJornada
    v-else-if="perto"
    data-aviso-perto
    tom="azul"
    icone="i-lucide-gauge"
    :titulo="t('CANAL_24H.AVISO.PERTO_TITULO')"
    :texto="t('CANAL_24H.AVISO.PERTO_TEXTO')"
  />
  <AvisoDaJornada
    v-if="outrosCanais"
    data-aviso-mesmo-numero
    tom="ambar"
    icone="i-lucide-copy"
    :titulo="t('CANAL_24H.AVISO.MESMO_NUMERO_TITULO', { nomes: outrosCanais })"
    :texto="t('CANAL_24H.AVISO.MESMO_NUMERO_TEXTO')"
  >
    <template #acoes>
      <BotaoDaJornada
        secundario
        :rotulo="t('CANAL_24H.AVISO.MESMO_NUMERO_BOTAO')"
        :para="{ name: 'settings_inbox_list', params: { accountId: contaId } }"
      />
    </template>
  </AvisoDaJornada>
</template>
