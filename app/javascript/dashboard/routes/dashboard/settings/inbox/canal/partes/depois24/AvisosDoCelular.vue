<script setup>
// #3669 (telas 43 a 45) — o que o WhatsApp avisou sobre este número (linha na frente) e o mesmo número ligado em outro
// canal (aviso em cima, o único que pede ação: apagar o canal que sobrou).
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
import { useSoPodeVerOCanal, useQuemMudaOCanal } from './soPodeVerOCanal';

const props = defineProps({
  estado: { type: Object, required: true },
  agora: { type: Number, required: true },
  contaId: { type: [Number, String], required: true },
  // 'topo': o aviso que pede ação (o mesmo número em outro canal), em cima. 'frente': o que o WhatsApp avisou sobre o
  // número vira uma linha de estado dentro da frente, porque não pede nada (diretor de arte, rodada 7).
  onde: { type: String, default: 'topo' },
});

const { t, locale } = useI18n();
// Quem só vê (#3791) não apaga canal: o aviso diz a quem pedir, sem o botão que leva à lista.
const soPodeVer = useSoPodeVerOCanal();
const quemMuda = useQuemMudaOCanal();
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
  <!-- O que pede ação vem primeiro; os avisos azuis só informam. -->
  <AvisoDaJornada
    v-if="onde === 'topo' && outrosCanais"
    data-aviso-mesmo-numero
    tom="ambar"
    icone="i-lucide-copy"
    :titulo="t('CANAL_24H.AVISO.MESMO_NUMERO_TITULO', { nomes: outrosCanais })"
    :texto="
      soPodeVer
        ? t('CANAL_24H.SO_VER.MESMO_NUMERO', { nomes: quemMuda })
        : t('CANAL_24H.AVISO.MESMO_NUMERO_TEXTO')
    "
  >
    <template v-if="!soPodeVer" #acoes>
      <BotaoDaJornada
        secundario
        :rotulo="t('CANAL_24H.AVISO.MESMO_NUMERO_BOTAO')"
        :para="{ name: 'settings_inbox_list', params: { accountId: contaId } }"
      />
    </template>
  </AvisoDaJornada>
  <template v-if="onde === 'frente'">
    <p
      v-if="limite || perto"
      :data-aviso-limite="limite ? '' : undefined"
      :data-aviso-perto="limite ? undefined : ''"
      class="flex items-start gap-2 m-0 text-sm text-n-slate-12"
    >
      <span
        class="size-4 mt-0.5 shrink-0 text-n-blue-11"
        :class="limite ? 'i-lucide-hourglass' : 'i-lucide-gauge'"
        aria-hidden="true"
      />
      {{
        limite
          ? limite.data
            ? t('CANAL_24H.AVISO.LIMITE_LINHA', { data: limite.data })
            : t('CANAL_24H.AVISO.LIMITE_LINHA_SEM_DATA')
          : t('CANAL_24H.AVISO.PERTO_LINHA')
      }}
    </p>
  </template>
</template>
